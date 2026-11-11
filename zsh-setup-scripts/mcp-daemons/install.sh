#!/usr/bin/env zsh
#
# MCP daemons: one launchd agent per shared MCP server, and the Claude Code
# user config that points at them. See setup.sh.
#
# Whitelisted in install-all's allowed_installer_paths — without that entry
# this file is silently skipped.

if [[ "${SKIP_MCP_DAEMONS_SETUP:-false}" == "true" ]]; then
  log_skip "Skipping MCP daemons setup."
  return 0
fi

source zsh-setup-scripts/mcp-daemons/setup.sh || return 1

local result=0
mcp_daemons_install_agents || result=1
mcp_daemons_register_claude || result=1
return $result
