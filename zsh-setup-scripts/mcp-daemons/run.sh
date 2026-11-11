#!/usr/bin/env zsh
#
# run.sh NAME — the launchd entry point of one MCP daemon (see setup.sh).
# Loads the secrets from ~/.config/.localrc, then replaces itself with the
# server, so launchd supervises the server process directly.

DOTFILES="${${(%):-%x}:A:h:h:h}"
LOG_LEVEL="${LOG_LEVEL:-WARN}" LOG_COLOR=never
source "${DOTFILES}/helpers_logging.zsh" || exit 1
source "${DOTFILES}/zsh-setup-scripts/mcp-daemons/setup.sh" || exit 1

name="$1"
if [[ -z "${MCP_DAEMONS[$name]-}" ]]; then
  log_error "mcp-daemons: unknown daemon '${name}'"
  exit 64
fi
package="$(mcp_daemons_field "$name" 1)"
binary="$(mcp_daemons_field "$name" 2)"
port="$(mcp_daemons_field "$name" 3)"

localrc="${XDG_CONFIG_HOME:-$HOME/.config}/.localrc"
# .localrc calls `src` (file-load tracing of the interactive shell).
(( $+functions[src] )) || src() { : }
if ! source "$localrc"; then
  log_error "mcp-daemons: cannot read ${localrc}"
  exit 1
fi

case "$name" in
  jev-mcp)
    export JEV_MCP_TRANSPORT=http HOST=127.0.0.1 PORT="$port"
    ;;
  growthbook)
    # Each request carries the GrowthBook key as a Bearer header.
    export GB_MCP_TRANSPORT=http GB_MCP_HOST=127.0.0.1 GB_MCP_PORT="$port" \
      GB_MCP_URL="http://127.0.0.1:${port}"
    ;;
esac

exec mise x "npm:${package}" -- "$binary"
