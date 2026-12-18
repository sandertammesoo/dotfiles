#!/bin/bash
# stack-down.sh: stop the Docker stack of a worktree before wt removes it, so that no containers are left behind.
# Run from the root of the worktree that is removed (the wt pre-remove hook does this).
#
# Only a repo with bin/worktree-stack (api) has a stack. In other repos the script does nothing.
# Always exits 0, so Docker trouble never blocks the removal.

set -u

[ -x bin/worktree-stack ] || exit 0
bin/worktree-stack down > /dev/null 2>&1 \
    || echo "stack-down: bin/worktree-stack down failed in $(pwd); stop its containers by hand (docker ps)." >&2
exit 0
