#!/bin/bash
# Re-points settings.json -> statusLine and subagentStatusLine at the wrappers.
#
# `npx ctxline-claude@latest` rewrites both back to the raw statusline.js, dropping
# the worktrunk segment and the subagent dir/branch segment. This hook asserts the
# wrappers again. It is idempotent, silent on the happy path, never fails a session.
#
# Wired two ways:
#   - SessionStart hook  (safety net; takes effect the session after a clobber)
#   - ctxline-update.sh  (runs it right after the installer; no lag)

SETTINGS="$HOME/.claude/settings.json"
WRAPPER="$HOME/.claude/hooks/statusline-wrapper.sh"
SUBWRAPPER="$HOME/.claude/hooks/subagent-statusline.js"
LOG="$HOME/.claude/cache/statusline-guard.log"

[ -x "$WRAPPER" ] || exit 0
[ -f "$SETTINGS" ] || exit 0

node - "$SETTINGS" "$WRAPPER" "$SUBWRAPPER" "$LOG" <<'NODE' 2>/dev/null
const fs = require('fs');
const [settingsPath, wrapper, subwrapper, logPath] = process.argv.slice(2);
const want = `bash ${wrapper}`;
const wantSub = `node ${subwrapper}`;

let s;
try { s = JSON.parse(fs.readFileSync(settingsPath, 'utf8')); } catch { process.exit(0); }

const fixes = [];
if (!s.statusLine || s.statusLine.command !== want) {
  fixes.push(`statusLine (was: ${s.statusLine ? s.statusLine.command : '(none)'})`);
  s.statusLine = { type: 'command', command: want };
}
// Only assert the subagent wrapper if it is actually installed; ctxline's own subagent
// mode is a fine standalone, and asserting a missing file would blank every row.
if (fs.existsSync(subwrapper) && (!s.subagentStatusLine || s.subagentStatusLine.command !== wantSub)) {
  fixes.push(`subagentStatusLine (was: ${s.subagentStatusLine ? s.subagentStatusLine.command : '(none)'})`);
  s.subagentStatusLine = { type: 'command', command: wantSub };
}
if (fixes.length === 0) process.exit(0);

// Atomic write: a torn settings.json would break far more than the statusline.
const tmp = settingsPath + '.guard.tmp';
try {
  fs.writeFileSync(tmp, JSON.stringify(s, null, 2) + '\n');
  fs.renameSync(tmp, settingsPath);
  fs.appendFileSync(logPath, `${new Date().toISOString()} repointed ${fixes.join('; ')}\n`);
} catch {
  try { fs.unlinkSync(tmp); } catch {}
}
NODE
exit 0
