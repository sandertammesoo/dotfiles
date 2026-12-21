#!/usr/bin/env zsh

# In a Rex pane, send URLs to the browser of the Rex app that owns the pane.
# On jupiter, `aws login` from a pane that ares opened then opens on ares.
# The Rex app needs Remote Control on (Settings > General). For OAuth
# callbacks to a local port, rex-open also needs REX_OPEN_TUNNEL_HOST.
# Outside Rex (a VNC terminal, plain ssh), keep the local browser.
if [[ -n "${REX_BLOCK:-}" ]] && command -v rex-open &> /dev/null; then
    export_n_log BROWSER="rex-open"
else
    log_skip "not a Rex pane or rex-open not found, keeping BROWSER"
fi
