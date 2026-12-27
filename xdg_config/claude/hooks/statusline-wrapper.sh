#!/bin/bash
# Composes a two-line Claude Code statusline:
#   1. hostname, then worktrunk — worktree / git / CI cells
#   2. ctxline    — model, context bar, 5h + weekly + model-scoped limits, cost, task
#
# Wired via settings.json -> statusLine.command, re-asserted by statusline-guard.sh
# so `npx ctxline-claude@latest` can overwrite statusline.js without losing this.
#
# ctxline always leads with its own dir segment and cannot be told not to. Line 1 above
# already names the worktree, so the reshuffle below drops that segment and rejoins what
# ctxline split, leaving one ctxline line instead of a near-empty "dir | model" row.
# COLUMNS=1 forces the split so the two halves arrive separately and can be rejoined
# after the drop. Both steps stay outside statusline.js so updates don't clobber them.
#
# NOTE: stdin is deliberately NOT piped to `wt`. With stdin, `wt list statusline
# --format=claude-code` also renders model, a context gauge and a rate-limit pace
# notice -- all of which ctxline covers on lines 2 and 3. Without stdin it falls back
# to cwd and emits only the worktree/git/CI cells. Pipe "$input" into it to get the
# full wt line, at the cost of showing model and context twice.

CTXLINE="$HOME/.claude/hooks/statusline.js"
WT="/opt/homebrew/bin/wt"
JQ="/opt/homebrew/bin/jq"

input=$(cat)

# Side channel for abtop: abtop-statusline.sh copies .rate_limits (5h + 7d) into
# ~/.claude/abtop-rate-limits.json, which abtop's quota panel reads. It prints nothing.
# Backgrounded so it never delays the statusline.
printf '%s' "$input" | bash "$HOME/.claude/abtop-statusline.sh" >/dev/null 2>&1 &

# Host label that starts line 1, so a session on the server is easy to tell from a local
# one. The main Mac is cyan and every other machine is bold magenta. $HOSTNAME is a bash
# builtin variable, so this starts no process.
host="${HOSTNAME%%.*}"
case "$host" in
  Ares) host_label=$'\033[36m'"$host"$'\033[0m' ;;
  *)    host_label=$'\033[1;35m'"$host"$'\033[0m' ;;
esac

# Line 1: worktree / git / CI cells for the session's cwd.
extra=''
if [ -x "$WT" ] && [ -x "$JQ" ]; then
  dir=$(printf '%s' "$input" | "$JQ" -r '.workspace.current_dir // empty' 2>/dev/null)
  if [ -n "$dir" ] && [ -d "$dir" ]; then
    extra=$("$WT" -C "$dir" list statusline --format=claude-code 2>/dev/null | head -1)
  fi
fi

# statusline.js is not in the dotfiles repo. Say how to get it instead of a bare row.
if [ ! -f "$CTXLINE" ]; then
  printf '%s %s\n%s' "$host_label" "$extra" 'ctxline is not installed: run bash ~/.claude/hooks/ctxline-update.sh'
  exit 0
fi

# Lines 2-3: COLUMNS=1 forces ctxline to always split rather than fit one line.
base=$(printf '%s' "$input" | COLUMNS=1 node "$CTXLINE")

# Drop ctxline's leading dir segment and flatten its two lines back into one. Dir is
# always the first segment ctxline pushes onto line 1 (before model and context), so
# shifting the first field is exact rather than a guess at which segment it is.
base=$(PARTS="$base" node <<'NODE'
const SEP = ' │ ';
const lines = String(process.env.PARTS ?? '').split('\n');
const top = (lines[0] ?? '').split(SEP);
if (top.length >= 2) top.shift();          // drop dir; line 1 already names the worktree
const rest = lines.slice(1).filter(Boolean);
process.stdout.write([...top, ...rest].join(SEP));
NODE
)

if [ -n "$extra" ]; then
  printf '%s %s\n%s' "$host_label" "$extra" "$base"
else
  printf '%s\n%s' "$host_label" "$base"
fi
