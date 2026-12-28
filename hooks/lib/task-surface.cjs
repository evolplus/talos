'use strict';

// hooks/lib/task-surface.cjs
// One reading of a task header's design fields, shared by every guard that asks
// "does this task carry a UI surface?" or "whose design record applies?".
//
// Consumers:
//   - fe-dev-design-contract-guard.cjs  (start gate:   may FE source be written?)
//   - design-substatus-validator.cjs    (confirm gate: is the handoff complete?)
//   - ui-task-readiness-guard.cjs       (closure gate: is the artifact set complete?)
//
// These gates run at different moments of the SAME task. When each parsed the
// header itself — or did not read it at all — a task one gate accepted as non-UI
// was refused by another, with no truthful header that satisfied both.
//
// Trust: `docs/plan/**` is orchestrator-only in the ownership map, so a dispatched
// role cannot edit its own task header. Callers must read the task file from the
// PROJECT root, never from the dispatched role's worktree copy.

const fs = require('fs');
const path = require('path');

function findTaskFile(projectRoot, taskId) {
  // docs/plan/phase-NN-name/tasks/<task-id>.md, in whichever phase holds it.
  if (!projectRoot || !taskId) return null;
  const planRoot = path.join(projectRoot, 'docs', 'plan');
  let phases = [];
  try { phases = fs.readdirSync(planRoot); } catch { return null; }
  for (const phase of phases) {
    const candidate = path.join(planRoot, phase, 'tasks', taskId + '.md');
    if (fs.existsSync(candidate)) return candidate;
  }
  return null;
}

function parseTaskMeta(content) {
  if (typeof content !== 'string') return null;
  // Header block only (everything up to the first H2).
  const lines = content.split(/\r?\n/);
  const headLines = [];
  for (let i = 0; i < Math.min(lines.length, 120); i++) {
    if (/^##\s+/.test(lines[i])) break;
    headLines.push(lines[i]);
  }
  const head = headLines.join('\n');
  // Consume the optional closing `**` after the colon in the `**Key:** value` bold
  // style (else `**Track:** be` captures `** be`, defeating the sentinel match).
  // Trailing `**` is also stripped.
  const track = (head.match(/^\s*-?\s*\**Track\**\s*:\s*\**\s*([^\r\n]+?)\s*\**\s*$/im) || [])[1] || '';
  const designSubStatus = (head.match(/^\s*-?\s*\**Design[\s-]*sub[\s-]*status\**\s*:\s*\**\s*([^\r\n]+?)\s*\**\s*$/im) || [])[1] || '';
  const linkedSurface = (head.match(/^\s*-?\s*\**Linked[\s-]*Surface\**\s*:\s*\**\s*([^\r\n]+?)\s*\**\s*$/im) || [])[1] || '';
  const designLineage = (head.match(/^\s*-?\s*\**Design[\s-]*lineage\**\s*:\s*([^\r\n]+)/im) || [])[1] || '';
  return {
    track: track.trim().toLowerCase(),
    designSubStatus: designSubStatus.trim().toLowerCase(),
    linkedSurface: linkedSurface.trim(),
    designLineage: designLineage.trim(),
  };
}

function readTaskMeta(taskFile) {
  try { return parseTaskMeta(fs.readFileSync(taskFile, 'utf8')); } catch { return null; }
}

// Values that mean "no UI surface" for `Linked Surface:` / `Design sub-status:`.
// Compared after normalizeSurface().
const NON_UI_SENTINELS = new Set(['', 'n/a', 'na', 'none', 'no', '—', '-', '–', 'tbd', 'null', 'nil']);

// Sentinels that say nothing was DECIDED: an empty value, an unfilled template
// placeholder (`(only when track is fe …)` normalizes to ''), or TBD. They are not
// a UI signal, but they are not a declaration that the task has no UI either.
const UNDECIDED_SENTINELS = new Set(['', 'tbd']);

// Task headers routinely record WHY a field is N/A, so strip the rationale before
// matching: an HTML comment, markdown emphasis/backticks, a parenthetical
// (`N/A (schema-only)`), and prose after a dash, semicolon or comma
// (`N/A — scaffold`).
function normalizeSurface(v) {
  if (typeof v !== 'string') return '';
  return v
    .replace(/<!--[\s\S]*?(?:-->|$)/g, ' ')
    .replace(/[*_`]/g, '')
    .split('(')[0]
    .split(/\s+[—–-]\s+|\s*[;,]\s*/)[0]
    .trim()
    .toLowerCase();
}

function isNonUISentinel(v) {
  return NON_UI_SENTINELS.has(normalizeSurface(v));
}

function isUITask(meta) {
  if (!meta) return false;
  // A real value in either field means the task carries a UI surface.
  if (meta.designSubStatus && !isNonUISentinel(meta.designSubStatus)) return true;
  if (meta.linkedSurface && !isNonUISentinel(meta.linkedSurface)) return true;
  // Every PRESENT field is a sentinel. If at least one was declared, that explicit
  // declaration outranks the track: otherwise a non-visual FE task could satisfy
  // the guard only by fabricating a design record.
  if (meta.designSubStatus || meta.linkedSurface) return false;
  // Track fallback — ONLY when neither field was declared: catches an FE task whose
  // header omits the design fields entirely. fe / be+fe / fe+be / fe&be etc.
  return /(^|[^a-z])fe([^a-z]|$)/i.test(meta.track);
}

// Stricter than `!isUITask(meta)`, for gates that OPEN on the answer. True only
// when the header positively states there is no UI surface: at least one field
// carries an explicit N/A-type value, neither carries a real one, and neither is
// TBD. Missing file, missing fields and unfilled placeholders are all false.
function declaresNonUI(meta) {
  if (!meta || isUITask(meta)) return false;
  const values = [meta.designSubStatus, meta.linkedSurface].map(normalizeSurface);
  if (values.includes('tbd')) return false;
  return values.some(v => !UNDECIDED_SENTINELS.has(v));
}

// Which task's design record applies to this task.
//
// `Design lineage: T-NNN` — a corrective task on a surface another task designed.
// The whole design record resolves from that id, so nobody has to author a second
// record of the same design.
//
// `Design lineage: T-NNN (handoff only)` — the design/FE split. A design task owns
// the confirmed HANDOFF; this task produces its OWN refs / visual-spec / by-task.
// The marker must be literal `handoff only` / `handoff-only`; prose such as "the
// handoff is the only artifact reused" does not match.
//
// Nothing is relaxed except which id names the files. One hop only: a lineage that
// itself declares a lineage is not followed. A self-reference or a value with no
// task id falls back to the task's own record.
const LINEAGE_ID_RE = /\b(T-\d+)\b/;

function resolveArtifactTaskId(meta, taskId) {
  const own = { artifactId: taskId, lineage: null, handoffOnly: false, handoffId: taskId, restId: taskId };
  if (!meta || !meta.designLineage) return own;
  const m = meta.designLineage.match(LINEAGE_ID_RE);
  if (!m || m[1] === taskId) return own;
  const lineage = m[1];
  const handoffOnly = /handoff[\s-]*only/i.test(meta.designLineage);
  return { artifactId: lineage, lineage, handoffOnly, handoffId: lineage, restId: handoffOnly ? taskId : lineage };
}

module.exports = {
  findTaskFile,
  parseTaskMeta,
  readTaskMeta,
  normalizeSurface,
  isNonUISentinel,
  isUITask,
  declaresNonUI,
  resolveArtifactTaskId,
};
