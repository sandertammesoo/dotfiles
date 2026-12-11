#!/bin/bash
# link-node-modules.sh: give a new web worktree its node_modules, so that bin/push-gate can run.
# Run from the new worktree root (the wt pre-start hook does this).
#
# For each package folder (root, admin, client, @fractory) without node_modules, the script looks for
# a long-lived checkout of the same repo whose package-lock.json is byte-identical and whose install matches it.
# Long-lived checkouts only: the primary checkout (<repo>/) and <repo>.staging/. A link to a short-lived
# feature worktree dangles when that worktree is removed, so feature worktrees are never a source.
# It links to the real folder (never to another link). A folder with no match gets its own
# `npm ci --ignore-scripts` (sub-packages also with --omit peer --omit optional, as the root postinstall does).
# A node_modules link whose target is gone is replaced.
# The links are shared: an npm install in one worktree changes the others.
# Then, if the worktree has a .husky folder, it runs `npx husky`, so that .husky/_ (the git hooks) exists.
# bash 3.2 compatible. Always exits 0, so a failed install never blocks the worktree.

set -u
here=$(pwd -P)

# The first entry of `git worktree list` is the primary checkout.
primary=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
long_lived=""
if [ -n "$primary" ]; then
  for wt in "$primary" "$primary.staging"; do
    [ -d "$wt" ] || continue
    [ "$(cd "$wt" && pwd -P)" = "$here" ] && continue
    long_lived="$long_lived$wt
"
  done
fi

# A byte-identical lockfile is not enough: the other checkout can hold an install older than its lockfile.
# npm writes node_modules/.package-lock.json on install; every non-optional package must be there at the same version.
installed_matches_lock='
const [lock, hidden] = process.argv.slice(1).map(f => require(require("path").resolve(f)).packages || {});
const stale = Object.entries(lock).filter(([k, p]) => k.startsWith("node_modules/") && !p.optional && hidden[k]?.version !== p.version);
process.exit(stale.length ? 1 : 0);'

for sub in . admin client @fractory; do
  [ -f "$sub/package-lock.json" ] || continue
  node -e 'const p = require(process.argv[1]); process.exit(Object.keys({ ...p.dependencies, ...p.devDependencies }).length ? 0 : 1)' \
    "$here/$sub/package.json" 2>/dev/null || continue
  label=${sub#./}; [ "$sub" = . ] && label=root
  if [ -L "$sub/node_modules" ] && [ ! -e "$sub/node_modules" ]; then
    echo "link-node-modules: $label: node_modules links to $(readlink "$sub/node_modules"), which does not exist. Replacing it."
    rm "$sub/node_modules"
  fi
  [ -e "$sub/node_modules" ] && continue
  src=""
  while IFS= read -r wt; do
    [ -n "$wt" ] || continue
    cand="$wt/$sub/node_modules"
    [ -d "$cand" ] || continue
    cmp -s "$wt/$sub/package-lock.json" "$sub/package-lock.json" || continue
    if ! node -e "$installed_matches_lock" "$sub/package-lock.json" "$cand/.package-lock.json" 2>/dev/null; then
      echo "link-node-modules: skip $cand: its install does not match package-lock.json (run npm ci there)."
      continue
    fi
    src=$(cd "$cand" && pwd -P) && break
  done <<EOF
$long_lived
EOF
  if [ -n "$src" ]; then
    ln -s "$src" "$sub/node_modules" && echo "link-node-modules: $label -> $src"
    continue
  fi
  echo "link-node-modules: $label: no long-lived checkout (primary or .staging) with the same package-lock.json and a matching install. Running npm ci --ignore-scripts in $here/${sub#./}."
  if [ "$sub" = . ]; then
    npm ci --ignore-scripts
  else
    (cd "$sub" && npm ci --ignore-scripts --omit peer --omit optional)
  fi || echo "link-node-modules: $label: npm ci failed. Run it again in $here/${sub#./}."
done

# Husky (web): the hooks live in .husky/_, which is gitignored, so each worktree needs its own copy.
# The `prepare` script that writes it does not run for a linked node_modules or for npm ci --ignore-scripts.
if [ -d .husky ] && [ -x node_modules/.bin/husky ]; then
  if npx husky >/dev/null && [ -d .husky/_ ]; then
    echo "link-node-modules: husky: hooks installed in $here/.husky/_"
  else
    echo "link-node-modules: husky: install failed. Run npx husky in $here."
  fi
fi
exit 0
