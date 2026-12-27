# shellcheck shell=zsh
# The wrapper joins the hostname, worktrunk and ctxline into two lines. ctxline is
# third-party and absent in CI, so a stub prints its split layout. The payload has no
# current_dir, so the wrapper skips worktrunk.

Describe 'Claude Code status row'
  setup() {
    REPO_ROOT="$PWD"
    TEST_DIR="$(mktemp -d)"
    mkdir -p "$TEST_DIR/.claude/hooks"
    printf '#!/bin/bash\ncat >/dev/null\n' > "$TEST_DIR/.claude/abtop-statusline.sh"
    # A mise shim does not resolve node under another HOME.
    NODE_DIR="$(dirname "$(node -p process.execPath)")"
  }
  cleanup() { rm -rf "$TEST_DIR"; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  stub_ctxline() {
    printf 'console.log("dir │ Model X │ C10");\nconsole.log("H5 │ W6");\n' \
      > "$TEST_DIR/.claude/hooks/statusline.js"
  }

  render() {
    printf '{"model":{"display_name":"Model X"}}' \
      | HOME="$TEST_DIR" HOSTNAME="$1" PATH="$NODE_DIR:/usr/bin:/bin" \
        bash "$REPO_ROOT/xdg_config/claude/hooks/statusline-wrapper.sh"
  }

  It 'prints the short hostname, then ctxline without its dir segment on one line'
    stub_ctxline
    When call render testhost.local
    The status should be success
    The line 1 of output should include 'testhost'
    The line 1 of output should not include '.local'
    The line 2 of output should equal 'Model X │ C10 │ H5 │ W6'
  End

  It 'says how to install ctxline when statusline.js is missing'
    When call render testhost
    The status should be success
    The line 1 of output should include 'testhost'
    The line 2 of output should include 'ctxline-update.sh'
  End

  Describe 'remind_claude_status_row()'
    remind() {
      LOG_ENABLED=true LOG_LEVEL=INFO LOG_COLOR=never HOME="$TEST_DIR" zsh -f -c '
        source ./helpers_logging.zsh; source ./helpers_misc.zsh; remind_claude_status_row' 2>&1
    }

    It 'prints the install command when ctxline is missing'
      When call remind
      The status should be success
      The output should include 'bash ~/.claude/hooks/ctxline-update.sh'
    End

    It 'is silent when ctxline is installed'
      stub_ctxline
      When call remind
      The status should be success
      The output should equal ''
    End
  End
End
