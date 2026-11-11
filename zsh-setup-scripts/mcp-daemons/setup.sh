#!/usr/bin/env zsh
#
# MCP daemons: stdio MCP servers that run once per machine as launchd agents
# and serve all Claude Code sessions over HTTP on loopback. Without them each
# session starts its own copy (about 50 MB each).
#
# Sourced by ./install.sh (install-all). Both servers serve stateless HTTP:
# they keep nothing between requests, so sessions cannot see each other.
#
# Secrets stay in ~/.config/.localrc. run.sh sources it at start, and the
# GrowthBook key reaches the server as a request header that Claude Code
# expands from the session environment (${GB_API_KEY}).

MCP_DAEMONS_DIR="${${(%):-%x}:A:h}"
MCP_DAEMONS_LABEL_PREFIX="com.sandertammesoo.mcp"

# name → "npm package@version|binary|port". Upgrade here, then run install.sh.
typeset -gA MCP_DAEMONS=(
  jev-mcp    "@jkudish/jev-mcp@0.14.7|jev-mcp|7841"
  growthbook "@growthbook/mcp@2.2.0|mcp|7842"
)

# mcp_daemons_field NAME INDEX — one field of a MCP_DAEMONS entry (1-based).
mcp_daemons_field() {
  local -a fields=("${(@s:|:)MCP_DAEMONS[$1]}")
  print -r -- "${fields[$2]}"
}

# mcp_daemons_install_agents — write and load one launchd agent per daemon.
mcp_daemons_install_agents() {
  local agents_dir="${MCP_DAEMONS_LAUNCH_AGENTS_DIR:-$HOME/Library/LaunchAgents}"
  local log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/mcp-daemons"
  local name label plist result=0

  mkdir -p "$agents_dir" "$log_dir" || return 1
  for name in ${(ko)MCP_DAEMONS}; do
    label="${MCP_DAEMONS_LABEL_PREFIX}.${name}"
    plist="${agents_dir}/${label}.plist"
    # launchd starts jobs with a minimal PATH. run.sh needs mise.
    cat > "$plist" <<EOF || { result=1; continue; }
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/zsh</string>
    <string>${MCP_DAEMONS_DIR}/run.sh</string>
    <string>${name}</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>${HOME}/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>5</integer>
  <key>StandardOutPath</key>
  <string>${log_dir}/${name}.log</string>
  <key>StandardErrorPath</key>
  <string>${log_dir}/${name}.log</string>
</dict>
</plist>
EOF

    # Over SSH there is no GUI domain to load into. launchd loads the plist
    # from ~/Library/LaunchAgents at the next GUI login.
    if ! launchctl print "gui/${UID}" &>/dev/null; then
      log_warn "mcp-daemons: no GUI session; ${name} loads at the next login: ${plist}"
      continue
    fi
    # bootout fails when the agent is not loaded yet; that is expected.
    # bootout finishes asynchronously: try bootstrap once more after a second.
    launchctl bootout "gui/${UID}/${label}" &>/dev/null
    if ! launchctl bootstrap "gui/${UID}" "$plist" 2>/dev/null \
      && ! { sleep 1; launchctl bootstrap "gui/${UID}" "$plist"; }; then
      log_error "mcp-daemons: launchctl could not load ${plist}"
      result=1
      continue
    fi
    log_success "mcp-daemons: ${name} loaded on 127.0.0.1:$(mcp_daemons_field "$name" 3)"
  done
  return $result
}

# mcp_daemons_register_claude — point the user-scope Claude Code config at
# the daemons. Replaces a stdio entry of the same name.
mcp_daemons_register_claude() {
  if ! command -v claude &>/dev/null; then
    log_skip "mcp-daemons: claude not installed; MCP config not changed"
    return 0
  fi
  local name url result=0
  local -a extra
  for name in ${(ko)MCP_DAEMONS}; do
    url="http://127.0.0.1:$(mcp_daemons_field "$name" 3)/mcp"
    extra=()
    # Single quotes: Claude Code expands the variable, so the key stays out
    # of ~/.claude.json.
    [[ "$name" == "growthbook" ]] && extra=(--header 'Authorization: Bearer ${GB_API_KEY}')
    claude mcp remove -s user "$name" &>/dev/null
    if claude mcp add -s user --transport http "$name" "$url" "${extra[@]}" &>/dev/null; then
      log_success "mcp-daemons: Claude Code uses ${name} at ${url}"
    else
      log_error "mcp-daemons: claude mcp add failed for ${name}"
      result=1
    fi
  done
  return $result
}
