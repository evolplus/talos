#!/usr/bin/env node
// .claude/hooks/fe-dev-design-contract-guard.cjs
// PreToolUse hook: refuses FE Dev source writes when `docs/uiux/refs/<task-id>.md`
// is absent, its frontmatter does not declare `Status: Frozen`, or it lacks the
// Reference Render / Visual Composition / Asset Export / Design Element
// manifests and implementation trace sections.
//
// Motivation (per the 2026-06-04 FR-022 batch-UI silent-drop incident):
//   FE Dev's "Design Contract Hard Rule" — "Never start UI implementation while
//   docs/uiux/refs/<task-id>.md is Draft" — was prose-only with no enforcement.
//   For T-168, FE Dev wrote frontend code (Scopes B/C/D) without ever producing
//   the design contract file; nothing refused the writes; the task closed `done`
//   while the UI surface was silently incomplete.
//
// What this hook does:
//   - Detect sub-agent context via the `.worktrees/fe-dev-<task-id>/` path segment.
//   - On Write / Edit / MultiEdit / NotebookEdit to a frontend source path,
//     extract <task-id>, look for `docs/uiux/refs/<task-id>.md` at worktree
//     and project root, verify it exists, its header declares `Status: Frozen`,
//     and it contains non-empty reference-render, composition, asset, element,
//     and implementation-trace evidence.
//   - Refuse the write (exit 2) with a kit-aware message if any check fails.
//   - Allow the write when the task header explicitly declares no UI surface
//     (`Design sub-status:` / `Linked Surface:` = `N/A`, `N/A (reason)`,
//     `N/A — reason`, ...). No honest design contract can exist for a scaffold,
//     build-script or pure-library task. Anything short of an explicit
//     declaration — task file missing, fields omitted, TBD, or a real value in
//     either field — still requires the contract.
//
// What this hook does NOT do:
//   - Block non-FE-Dev contexts (BE Dev, QA-Exec, Orchestrator). Those are
//     covered by source-code-write-guard.cjs and orchestrator-write-guard.cjs.
//   - Inspect Bash redirects (consistent with source-code-write-guard).
//   - Check anything outside frontend source paths.
//
// Hook protocol:
//   - stdin: { tool_name, tool_input, cwd, ... }
//   - exit 0: allow
//   - exit 2: block (stderr message shown to agent)
//
// Per CLAUDE.md §10 Hard Rules + parallel-execution.md §4 design lifecycle Step 5
// + fe-dev.md § Design Contract.

'use strict';

const fs = require('fs');
const path = require('path');
const { stripFencedCodeBlocks } = require('./lib/strip-fences.cjs');
const IDS = require('./lib/artifact-ids.cjs');
const { findTaskFile, readTaskMeta, declaresNonUI } = require('./lib/task-surface.cjs');

// ─── Frontend source extensions ───
const FE_SOURCE_EXTENSIONS = new Set([
  '.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs',
  '.vue', '.svelte',
  '.css', '.scss', '.less',
  '.html',
  '.dart', '.swift', '.kt',
]);

const SRC_SEGMENT_RE = /(^|\/)src\//;
const E2E_SPEC_RE = /(^|\/)e2e\/.*\.(spec|test)\.(ts|tsx|js|jsx)$/;
const EXCLUDED_SEGMENTS = ['node_modules', 'dist', 'build', 'out', '.output', '.claude', 'docs', '.git'];

// fe-dev worktree detection: matches `<...>/.worktrees/fe-dev-<task-id>/<...>`
// <task-id> may contain letters, digits, dashes (e.g. T-168, T-FR021-DESIGN).
const FE_DEV_WORKTREE_RE = /\.worktrees\/fe-dev-([A-Za-z0-9][A-Za-z0-9_-]*?)(?:\/|$)/;

function hasFrontendExtension(p) {
  const lastDot = p.lastIndexOf('.');
  if (lastDot === -1) return false;
  return FE_SOURCE_EXTENSIONS.has(p.slice(lastDot).toLowerCase());
}

function isExcluded(p) {
  for (const seg of EXCLUDED_SEGMENTS) {
    if (p.includes('/' + seg + '/')) return true;
  }
  return false;
}

function isFrontendSourcePath(p) {
  if (typeof p !== 'string' || !p) return false;
  if (isExcluded(p)) return false;
  if (!hasFrontendExtension(p)) return false;
  return SRC_SEGMENT_RE.test(p) || E2E_SPEC_RE.test(p);
}

function extractPaths(toolName, toolInput) {
  if (!toolInput || typeof toolInput !== 'object') return [];
  switch (toolName) {
    case 'Write':
    case 'Edit':
    case 'MultiEdit':
    case 'NotebookEdit':
      return [toolInput.file_path, toolInput.notebook_path].filter(Boolean);
    default:
      return [];
  }
}

function resolveContext(cwd, candidates) {
  const tryString = (raw) => {
    if (typeof raw !== 'string' || !raw) return null;
    // Anchor a relative `.worktrees/<name>/...` path on the event cwd, or the
    // project root (and with it the task file) cannot be located.
    const s = !path.isAbsolute(raw) && cwd ? path.resolve(cwd, raw) : raw;
    const m = s.match(FE_DEV_WORKTREE_RE);
    if (!m) return null;
    const taskId = m[1];
    const idx = s.indexOf('/.worktrees/');
    const projectRoot = idx >= 0 ? s.slice(0, idx) : null;
    // worktreeRoot ends right after `fe-dev-<task-id>`
    let worktreeRoot = null;
    if (projectRoot) {
      worktreeRoot = path.join(projectRoot, '.worktrees', 'fe-dev-' + taskId);
    }
    return { taskId, projectRoot, worktreeRoot };
  };
  let ctx = tryString(cwd);
  if (!ctx) {
    for (const p of candidates) {
      ctx = tryString(p);
      if (ctx) break;
    }
  }
  return ctx;
}

// ─── Frozen check ───
function readsFrozen(content) {
  if (typeof content !== 'string') return false;
  const lines = stripFencedCodeBlocks(content).split(/\r?\n/);
  const head = [];
  for (let i = 0; i < Math.min(lines.length, 80); i++) {
    head.push(lines[i]);
    if (/^##\s+/.test(lines[i])) break;
  }
  const headerBlob = head.join('\n');
  return /^\s*-?\s*\**Status\**\s*:\s*Frozen\b/im.test(headerBlob);
}

function hasHeading(content, heading) {
  if (typeof content !== 'string') return false;
  const stripped = stripFencedCodeBlocks(content);
  const escaped = heading.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const re = new RegExp('^#{2,6}\\s+' + escaped + '\\s*$', 'im');
  return re.test(stripped);
}

function getSection(content, heading) {
  if (typeof content !== 'string') return '';
  const lines = stripFencedCodeBlocks(content).split(/\r?\n/);
  const escaped = heading.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const re = new RegExp('^#{2,6}\\s+' + escaped + '\\s*$', 'i');
  let start = -1;
  for (let i = 0; i < lines.length; i++) {
    if (re.test(lines[i])) { start = i; break; }
  }
  if (start === -1) return '';
  const out = [lines[start]];
  for (let i = start + 1; i < lines.length; i++) {
    if (/^#{1,6}\s+/.test(lines[i])) break;
    out.push(lines[i]);
  }
  return out.join('\n');
}

function sectionHasDemRow(content, heading) {
  return IDS.idPattern('DEM').test(getSection(content, heading));
}

function sectionMatches(content, heading, pattern) {
  return pattern.test(getSection(content, heading));
}

function designContractIssues(content) {
  const issues = [];
  const required = [
    'Reference Render',
    'Visual Composition Contract',
    'Asset Export Manifest',
    'Design Element Manifest',
    'Asset Implementation Trace Matrix',
    'Composition Implementation Trace Matrix',
    'Implementation Trace Matrix',
  ];
  if (typeof content !== 'string') {
    return required.map(h => 'missing ## ' + h);
  }
  const stripped = stripFencedCodeBlocks(content);
  for (const heading of required) {
    const escaped = heading.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const re = new RegExp('^#{2,6}\\s+' + escaped + '\\s*$', 'im');
    if (!re.test(stripped)) issues.push('missing ## ' + heading);
  }
  if (hasHeading(content, 'Design Element Manifest') && !sectionHasDemRow(content, 'Design Element Manifest')) {
    issues.push(IDS.describeMismatch('DEM', getSection(content, 'Design Element Manifest'), 'Design Element Manifest'));
  }
  if (hasHeading(content, 'Implementation Trace Matrix') && !sectionHasDemRow(content, 'Implementation Trace Matrix')) {
    issues.push(IDS.describeMismatch('DEM', getSection(content, 'Implementation Trace Matrix'), 'Implementation Trace Matrix'));
  }
  if (hasHeading(content, 'Reference Render') &&
      !sectionMatches(content, 'Reference Render', /\b(Node ID|Figma Node ID)\b[\s\S]*\b(SHA-?256|checksum)\b/i)) {
    issues.push('## Reference Render lacks node/checksum evidence');
  }
  if (hasHeading(content, 'Visual Composition Contract') &&
      !sectionMatches(content, 'Visual Composition Contract', /\b(viewport|layer order|root layout|constraints?)\b/i)) {
    issues.push('## Visual Composition Contract lacks layout evidence');
  }
  for (const heading of ['Asset Export Manifest', 'Asset Implementation Trace Matrix']) {
    if (hasHeading(content, heading) && !sectionMatches(content, heading, IDS.idOrNonePattern('AST'))) {
      issues.push(IDS.describeMismatch('AST', getSection(content, heading), heading));
    }
  }
  if (hasHeading(content, 'Asset Export Manifest') &&
      sectionMatches(content, 'Asset Export Manifest', IDS.rowPattern('AST', '\\bblocked\\b'))) {
    issues.push('## Asset Export Manifest contains blocked assets');
  }
  if (hasHeading(content, 'Composition Implementation Trace Matrix') &&
      !sectionMatches(content, 'Composition Implementation Trace Matrix', IDS.idOrNonePattern('CMP'))) {
    issues.push(IDS.describeMismatch('CMP', getSection(content, 'Composition Implementation Trace Matrix'), 'Composition Implementation Trace Matrix'));
  }
  return issues;
}

function checkDesignContract(projectRoot, taskId, worktreeRoot) {
  const candidates = [];
  if (worktreeRoot) candidates.push(path.join(worktreeRoot, 'docs', 'uiux', 'refs', taskId + '.md'));
  if (projectRoot)  candidates.push(path.join(projectRoot,  'docs', 'uiux', 'refs', taskId + '.md'));
  candidates.push(path.join('docs', 'uiux', 'refs', taskId + '.md'));

  let foundPath = null;
  let frozen = false;
  let issues = [];
  for (const c of candidates) {
    try {
      if (fs.existsSync(c)) {
        foundPath = c;
        const content = fs.readFileSync(c, 'utf8');
        frozen = readsFrozen(content);
        issues = designContractIssues(content);
        if (frozen && issues.length === 0) break;
      }
    } catch { /* keep looking */ }
  }
  return { foundPath, frozen, issues, candidates };
}

async function main() {
  // Escape hatch — operator-explicit, session-wide override. A non-UI FE task does
  // not need it: declare the task's design fields N/A in its header instead.
  // Document rationale per task in the task file's Notes section.
  if (process.env.CLAUDE_SKIP_DESIGN_CONTRACT_CHECK === '1') {
    process.stderr.write(
      'fe-dev-design-contract-guard: CLAUDE_SKIP_DESIGN_CONTRACT_CHECK=1 — bypass active.\n' +
      '  Use only for non-UI FE tasks (pure refactor / no design surface).\n' +
      '  Document rationale in the task file Notes section.\n'
    );
    process.exit(0);
  }

  let raw = '';
  process.stdin.setEncoding('utf8');
  for await (const chunk of process.stdin) raw += chunk;
  if (!raw.trim()) process.exit(0);

  let event;
  try { event = JSON.parse(raw); }
  catch (e) {
    process.stderr.write('fe-dev-design-contract-guard: malformed event JSON: ' + e.message + '\n');
    process.exit(0);
  }

  const toolName = event.tool_name || '';
  const toolInput = event.tool_input || {};
  const cwd = event.cwd || '';
  const candidates = extractPaths(toolName, toolInput);

  const ctx = resolveContext(cwd, candidates);
  if (!ctx) process.exit(0); // not an fe-dev worktree context — not our concern

  const feSourcePath = candidates.find(isFrontendSourcePath);
  if (!feSourcePath) process.exit(0); // fe-dev cwd but writing docs / config / non-FE — pass

  const { foundPath, frozen, issues, candidates: lookupPaths } = checkDesignContract(
    ctx.projectRoot, ctx.taskId, ctx.worktreeRoot
  );

  if (frozen && issues.length === 0) process.exit(0);

  // Read from the project root only: docs/plan/** is Orchestrator-owned there, so
  // the dispatched role cannot exempt itself through its worktree copy.
  const taskFile = findTaskFile(ctx.projectRoot, ctx.taskId);
  const meta = taskFile ? readTaskMeta(taskFile) : null;
  if (declaresNonUI(meta)) process.exit(0);

  const surfaceNote = !meta
    ? 'task file docs/plan/*/tasks/' + ctx.taskId + '.md was not found or not readable, so the task is treated as UI-bearing.'
    : 'task header has Design sub-status: ' + (meta.designSubStatus || '(not declared)') +
      '; Linked Surface: ' + (meta.linkedSurface || '(not declared)') +
      ' - not an explicit non-UI declaration.';

  let reason;
  if (!foundPath) {
    reason = 'Did not find docs/uiux/refs/' + ctx.taskId + '.md at any of:\n' +
      lookupPaths.map(c => '    ' + c).join('\n');
  } else if (!frozen) {
    reason = 'Found ' + foundPath + ' but its header does not declare `Status: Frozen`.';
  } else {
    reason = 'Found ' + foundPath + ' and it is Frozen, but required sections are missing or empty: ' +
      issues.join(', ') + '.';
  }

  process.stderr.write(
    'fe-dev-design-contract-guard: BLOCKED — FE Dev ' + toolName + ' on ' + feSourcePath + '.\n' +
    '  Task: ' + ctx.taskId + '\n' +
    '  Reason: per-task design contract is not Frozen and content-complete.\n' +
    '  ' + reason + '\n' +
    '  UI surface: ' + surfaceNote + '\n\n' +
    '  Per .claude/agents/_templates/fe-dev.md § Design Contract Hard Rules:\n' +
    '    "Never start UI implementation while `docs/uiux/refs/<task-id>.md` is `Draft`."\n' +
    '    The Frozen refs file must also include non-empty reference-render, composition, asset-export, element, and trace rows.\n\n' +
    '  Per CLAUDE.md §10 Hard Rules:\n' +
    '    "Design-implementation symmetry — artifact absence is a closure-blocker,\n' +
    '     not a vacuous pass."\n\n' +
    '  Correct procedure (parallel-execution.md §4 Step 5 + fe-dev.md):\n' +
    '    1. Read docs/uiux/handoffs/' + ctx.taskId + '.md (Designer\'s confirmed handoff).\n' +
    '    2. Use the Figma MCP server (read-only) to pull pinned nodes / tokens / snapshots.\n' +
    '    3. Verify the Figma file version matches the user-confirmed version in master plan.\n' +
    '    4. Write docs/uiux/refs/' + ctx.taskId + '.md with extracted tokens + node IDs +\n' +
    '       reference render + composition + asset export/use traces + Design Element Manifest + Implementation Trace Matrix;\n' +
    '       set `Status: Frozen` once all checks pass.\n' +
    '    5. THEN proceed to source-code implementation.\n\n' +
    '  If this task has NO UI surface (scaffold, build script, pure library code), do not write a\n' +
    '  design contract for it. Ask the Orchestrator to declare it in the task header, which this role\n' +
    '  does not own: `Design sub-status: N/A - <reason>` and `Linked Surface: N/A - <reason>`.\n\n' +
    '  Escape hatch (operator-explicit; disables this check for EVERY task in the session):\n' +
    '  CLAUDE_SKIP_DESIGN_CONTRACT_CHECK=1 (set in the env Claude Code is LAUNCHED with; an inline prefix or a Bash-call export never reaches hooks)\n' +
    '  Document the rationale in the task file\'s Notes section.\n'
  );
  process.exit(2);
}

main().catch(err => {
  process.stderr.write('fe-dev-design-contract-guard: unexpected error: ' + (err && err.stack || err) + '\n');
  process.exit(0);
});
