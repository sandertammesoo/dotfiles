#!/bin/bash
# fresh-base.sh <remote> <default-branch>: move a just-cut branch from a stale local default branch to the remote one.
# Run from the new worktree root (the wt pre-start hook does this).
#
# wt switch --create cuts from the LOCAL default branch, which lags <remote>/<default-branch> when nobody pulled it.
# The script acts only when the new branch is still equal to the local default branch (no own commits) and the
# remote branch is strictly ahead of it. Then it resets the branch to the remote branch. Any other case changes
# nothing. Always exits 0, so a failed fetch never blocks the worktree.

set -u
remote=${1:-origin}
default=${2:-production}

git fetch -q "$remote" "$default" 2>/dev/null || { echo "fresh-base: git fetch $remote $default failed; the branch keeps its base."; exit 0; }

head=$(git rev-parse -q --verify HEAD) || exit 0
local_tip=$(git rev-parse -q --verify "refs/heads/$default") || exit 0
remote_tip=$(git rev-parse -q --verify "refs/remotes/$remote/$default") || exit 0

[ "$head" = "$local_tip" ] || exit 0
[ "$head" = "$remote_tip" ] && exit 0
git merge-base --is-ancestor "$head" "$remote_tip" || exit 0
git diff --quiet && git diff --cached --quiet || exit 0

git reset -q --hard "$remote_tip" && echo "fresh-base: local $default was behind $remote/$default; the new branch now starts at $remote/$default ($(git rev-parse --short HEAD))."
exit 0
