#!/bin/bash
# Install ctxline, then restore the worktrunk wrapper in settings.json.
# Use this instead of calling `npx ctxline-claude` directly. It also does the first
# install on a new machine: statusline.js and the statusLine entry are not in dotfiles.
#
# Pinned on purpose. Releases after 1.6.2 can replace statusline.js in the background
# from GitHub (seen in 1.8.1), and 1.8.1 prints nothing in the `subagent` mode that
# subagent-statusline.js needs. Read both before you raise the pin.
set -e
CTXLINE_VERSION="1.6.2"
npx --yes "ctxline-claude@${CTXLINE_VERSION}"
bash "$HOME/.claude/hooks/statusline-guard.sh"
echo "statusLine re-pointed at statusline-wrapper.sh — restart Claude Code."
