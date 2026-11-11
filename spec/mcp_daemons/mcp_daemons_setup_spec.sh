# shellcheck shell=zsh
# ShellSpec tests for the MCP daemons (zsh-setup-scripts/mcp-daemons).
#
# The tests use a temp LaunchAgents directory and stub launchctl and claude
# commands on PATH. Nothing is loaded into the real launchd domain.

Describe 'MCP daemons (mcp-daemons/setup.sh)'
  setup() {
    REPO_ROOT="$PWD"
    TEST_DIR="$(mktemp -d)"
    CALLS="${TEST_DIR}/calls"
    : > "$CALLS"

    export LOG_LEVEL="ERROR" LOG_ENABLED=true LOG_COLOR=never
    source "${REPO_ROOT}/helpers_logging.zsh"

    ORIG_XDG_STATE_HOME="${XDG_STATE_HOME-}"
    export XDG_STATE_HOME="${TEST_DIR}/state"
    export MCP_DAEMONS_LAUNCH_AGENTS_DIR="${TEST_DIR}/LaunchAgents"
    source "${REPO_ROOT}/zsh-setup-scripts/mcp-daemons/setup.sh"
    JEV_PLIST="${MCP_DAEMONS_LAUNCH_AGENTS_DIR}/${MCP_DAEMONS_LABEL_PREFIX}.jev-mcp.plist"

    local bin="${TEST_DIR}/bin"
    mkdir -p "$bin"
    # STUB_NO_GUI=true: `launchctl print gui/<uid>` fails, as in an SSH session.
    printf '#!/bin/sh\necho "launchctl $*" >> "%s"\n[ "$1" = print ] && [ "${STUB_NO_GUI:-false}" = true ] && exit 113\nexit 0\n' "$CALLS" > "$bin/launchctl"
    printf '#!/bin/sh\necho "claude $*" >> "%s"\n' "$CALLS" > "$bin/claude"
    chmod +x "$bin"/*
    ORIG_PATH="$PATH"
    export PATH="${bin}:${PATH}"
    rehash
  }

  cleanup() {
    export PATH="$ORIG_PATH" XDG_STATE_HOME="$ORIG_XDG_STATE_HOME"
    unset STUB_NO_GUI
    rehash
    rm -rf "$TEST_DIR"
  }

  BeforeEach 'setup'
  AfterEach 'cleanup'

  Describe 'mcp_daemons_install_agents'
    It 'writes a kept-alive agent that runs run.sh with the daemon name'
      When call mcp_daemons_install_agents
      The status should be success
      The contents of file "$JEV_PLIST" should include "<string>${MCP_DAEMONS_DIR}/run.sh</string>"
      The contents of file "$JEV_PLIST" should include '<string>jev-mcp</string>'
      The contents of file "$JEV_PLIST" should include '<key>KeepAlive</key>'
    End

    It 'writes plists that plutil accepts'
      install_and_lint() {
        mcp_daemons_install_agents && plutil -lint -s "$MCP_DAEMONS_LAUNCH_AGENTS_DIR"/*.plist
      }
      When call install_and_lint
      The status should be success
    End

    It 'reloads each agent in the GUI domain'
      When call mcp_daemons_install_agents
      The status should be success
      The contents of file "$CALLS" should include "launchctl bootout gui/${UID}/${MCP_DAEMONS_LABEL_PREFIX}.growthbook"
      The contents of file "$CALLS" should include "launchctl bootstrap gui/${UID} ${JEV_PLIST}"
    End

    It 'writes the plist but does not load it without a GUI session'
      export STUB_NO_GUI=true
      When call mcp_daemons_install_agents
      The status should be success
      The path "$JEV_PLIST" should be file
      The contents of file "$CALLS" should not include 'bootstrap'
    End
  End

  Describe 'mcp_daemons_register_claude'
    It 'registers each daemon as a loopback HTTP server'
      When call mcp_daemons_register_claude
      The status should be success
      The contents of file "$CALLS" should include 'claude mcp add -s user --transport http jev-mcp http://127.0.0.1:7841/mcp'
    End

    It 'passes the GrowthBook key as an unexpanded variable, never its value'
      export GB_API_KEY="secret-value"
      When call mcp_daemons_register_claude
      The status should be success
      The contents of file "$CALLS" should include 'Authorization: Bearer ${GB_API_KEY}'
      The contents of file "$CALLS" should not include 'secret-value'
    End
  End

  Describe 'run.sh'
    It 'refuses an unknown daemon name'
      When run command zsh "${REPO_ROOT}/zsh-setup-scripts/mcp-daemons/run.sh" nope
      The status should equal 64
      The stderr should include "unknown daemon 'nope'"
    End
  End
End
