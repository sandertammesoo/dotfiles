#!/usr/bin/env node
// subagentStatusLine wrapper: adds "dir ⎇ branch" to each of ctxline's subagent rows.
//
// ctxline renders "name │ model · effort │ context │ ⏱ elapsed" from the task object
// but ignores its `cwd` field, so rows for subagents in different worktrees look alike.
// This runs ctxline unchanged and splices a dir/branch segment in after the name, so
// `npx ctxline-claude@latest` can overwrite statusline.js without losing it.
//
// The segment is added only for a task whose cwd differs from the session's (the
// payload's top-level `cwd`). Most subagents inherit the session's worktree, and
// repeating it on every row costs width to say what the main status line already
// says. A row that IS somewhere else -- worktree isolation, another repo -- is
// exactly the one worth marking, and it is the only one marked.
//
// Branch comes from reading .git/HEAD directly rather than shelling out to git or wt:
// this runs once per task per refresh tick, and ctxline's subagent path caps its own
// stdin read at 500ms.

const fs = require('fs');
const path = require('path');
const { execFile } = require('child_process');

const CTXLINE = path.join(process.env.HOME, '.claude', 'hooks', 'statusline.js');
const SEP = ' │ ';
// Agent labels are free text and run long ("Parsing sessionTransfer.svelte.ts.html
// coverage totals"), which pushes model/context/elapsed to a different column on every
// row. Capping AND padding to one width lines those columns up down the panel.
const LABEL_WIDTH = 40;
const DIM = '\x1b[2m';
const RESET = '\x1b[0m';

// Walk up from dir to the repo, then resolve the git dir. A linked worktree has a
// `.git` *file* holding "gitdir: <path>", which is where that worktree's HEAD lives —
// so this reports the worktree's own branch, not the main checkout's.
function resolveGitDir(dir) {
  let cur = path.resolve(dir);
  for (let i = 0; i < 64; i++) {
    const dotGit = path.join(cur, '.git');
    try {
      const st = fs.statSync(dotGit);
      if (st.isDirectory()) return dotGit;
      if (st.isFile()) {
        const m = fs.readFileSync(dotGit, 'utf8').match(/^gitdir:\s*(.+)$/m);
        if (m) return path.resolve(cur, m[1].trim());
      }
    } catch {}
    const parent = path.dirname(cur);
    if (parent === cur) break;
    cur = parent;
  }
  return null;
}

function getBranch(dir) {
  const gitDir = resolveGitDir(dir);
  if (!gitDir) return '';
  try {
    const head = fs.readFileSync(path.join(gitDir, 'HEAD'), 'utf8').trim();
    const m = head.match(/^ref:\s*refs\/heads\/(.+)$/);
    return m ? m[1] : head.slice(0, 7); // detached HEAD -> short sha
  } catch {
    return '';
  }
}

// "dirname ⎇ branch", dimmed like ctxline dims its own branch.
function locationSegment(cwd) {
  if (!cwd) return '';
  const name = path.basename(cwd);
  if (!name) return '';
  const branch = getBranch(cwd);
  return branch ? `${name} ${DIM}⎇ ${branch}${RESET}` : name;
}

// Cap at LABEL_WIDTH, then pad to it. ctxline writes the label as plain text (no ANSI),
// so plain .length is the rendered width here.
function fitLabel(label) {
  const trimmed = label.length > LABEL_WIDTH ? label.slice(0, LABEL_WIDTH - 1) + '…' : label;
  return trimmed.padEnd(LABEL_WIDTH);
}

let input = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', c => (input += c));
process.stdin.on('end', () => {
  let locations = new Map();
  try {
    const payload = JSON.parse(input);
    const tasks = payload.tasks || [];
    const sessionCwd = payload.cwd ? path.resolve(payload.cwd) : null;
    for (const t of tasks) {
      if (!t || !t.id || !t.cwd) continue;
      if (sessionCwd && path.resolve(t.cwd) === sessionCwd) continue;
      const seg = locationSegment(t.cwd);
      if (seg) locations.set(t.id, seg);
    }
  } catch {}

  // Hand ctxline the untouched payload and splice into what it returns. Any failure
  // falls through to emitting nothing, which keeps Claude Code's default rows.
  const child = execFile('node', [CTXLINE, 'subagent'], { timeout: 2000 }, (err, stdout) => {
    if (err || !stdout) return process.exit(0);
    const out = stdout
      .split('\n')
      .filter(Boolean)
      .map(line => {
        try {
          const row = JSON.parse(line);
          if (row.content) {
            const parts = row.content.split(SEP);
            parts[0] = fitLabel(parts[0]);
            const seg = locations.get(row.id);
            if (seg) parts.splice(1, 0, seg); // after the agent name, before model
            row.content = parts.join(SEP);
          }
          return JSON.stringify(row);
        } catch {
          return line;
        }
      })
      .join('\n');
    process.stdout.write(out + '\n', () => process.exit(0));
  });
  child.stdin.end(input);
});
