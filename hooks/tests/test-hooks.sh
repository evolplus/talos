#!/usr/bin/env bash
# Tests for all hooks in .claude/hooks/.
# Pipes synthetic Claude Code events through each hook and asserts exit codes
# plus stdout/stderr content where relevant.
#
# Usage:  bash .claude/hooks/tests/test-hooks.sh

set -u
HOOKS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PRIVACY="$HOOKS_DIR/privacy-check.cjs"
VALIDATOR="$HOOKS_DIR/plan-update-validator.cjs"
SRS_GUARD="$HOOKS_DIR/srs-status-guard.cjs"
OI_GATE="$HOOKS_DIR/open-issues-triage-gate.cjs"
MP_GUARD="$HOOKS_DIR/master-plan-write-guard.cjs"
SESSION_INIT="$HOOKS_DIR/session-init-summary.cjs"
DISPATCH_GC="$HOOKS_DIR/dispatch-journal-gc.cjs"
ROLE_GUARD="$HOOKS_DIR/kit-role-dispatch-guard.cjs"
SCENARIOS_VALIDATOR="$HOOKS_DIR/acceptance-scenarios-validator.cjs"
SELF_CONTAINMENT="$HOOKS_DIR/self-containment-validator.cjs"
EXT_ADEQUACY="$HOOKS_DIR/external-integration-adequacy-validator.cjs"
ENV_CONFIG="$HOOKS_DIR/environment-config-validator.cjs"
SRS_DESIGN_FLOW="$HOOKS_DIR/srs-design-flow-validator.cjs"
DESIGN_SUBSTATUS="$HOOKS_DIR/design-substatus-validator.cjs"
PLAN_CONSISTENCY="$HOOKS_DIR/plan-consistency-validator.cjs"
ORCH_WRITE_GUARD="$HOOKS_DIR/orchestrator-write-guard.cjs"
ORCH_BASH_GUARD="$HOOKS_DIR/orchestrator-bash-guard.cjs"
LOCAL_GIT_GUARD="$HOOKS_DIR/local-worktree-git-guard.cjs"
PLAN_UPDATE_LOCATION_GUARD="$HOOKS_DIR/plan-update-location-guard.cjs"
QA_EVIDENCE="$HOOKS_DIR/qa-runtime-evidence-validator.cjs"
INT_DOD="$HOOKS_DIR/integration-dod-validator.cjs"
COMMIT_CHECK="$HOOKS_DIR/task-completion-commit-check.cjs"
DOCKER_GUARD="$HOOKS_DIR/docker-scope-guard.cjs"
SRC_GUARD="$HOOKS_DIR/source-code-write-guard.cjs"

PASS=0
FAIL=0
STDOUT_TMP="$(mktemp)"
STDERR_TMP="$(mktemp)"
FIX_ROOT="$(mktemp -d)"
trap 'rm -rf "$STDOUT_TMP" "$STDERR_TMP" "$FIX_ROOT"' EXIT

run_exit() {
  # name, expected_exit, hook, payload, [extra-env]
  local name="$1" expected="$2" hook="$3" payload="$4" extraenv="${5:-}"
  unset CLAUDE_PRIVACY_OK CLAUDE_ORCHESTRATOR CLAUDE_PROJECT_DIR
  local actual
  if [ -n "$extraenv" ]; then
    printf '%s' "$payload" | env $extraenv node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  else
    printf '%s' "$payload" | node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  fi
  actual=$?
  if [ "$actual" = "$expected" ]; then
    printf "  PASS  %s\n" "$name"
    PASS=$((PASS+1))
  else
    printf "  FAIL  %s (expected exit %s, got %s)\n" "$name" "$expected" "$actual"
    sed 's/^/        stdout: /' "$STDOUT_TMP"
    sed 's/^/        stderr: /' "$STDERR_TMP"
    FAIL=$((FAIL+1))
  fi
}

run_stdout_contains() {
  # name, hook, payload, expected_substring, [extra-env]
  local name="$1" hook="$2" payload="$3" needle="$4" extraenv="${5:-}"
  unset CLAUDE_PRIVACY_OK CLAUDE_ORCHESTRATOR CLAUDE_PROJECT_DIR
  if [ -n "$extraenv" ]; then
    printf '%s' "$payload" | env $extraenv node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  else
    printf '%s' "$payload" | node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  fi
  if grep -qF "$needle" "$STDOUT_TMP"; then
    printf "  PASS  %s\n" "$name"
    PASS=$((PASS+1))
  else
    printf "  FAIL  %s (stdout missing: %s)\n" "$name" "$needle"
    sed 's/^/        stdout: /' "$STDOUT_TMP"
    FAIL=$((FAIL+1))
  fi
}

run_stdout_silent() {
  # name, hook, payload, [extra-env]
  local name="$1" hook="$2" payload="$3" extraenv="${4:-}"
  unset CLAUDE_PRIVACY_OK CLAUDE_ORCHESTRATOR CLAUDE_PROJECT_DIR
  if [ -n "$extraenv" ]; then
    printf '%s' "$payload" | env $extraenv node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  else
    printf '%s' "$payload" | node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  fi
  if [ ! -s "$STDOUT_TMP" ]; then
    printf "  PASS  %s\n" "$name"
    PASS=$((PASS+1))
  else
    printf "  FAIL  %s (expected silent stdout, got:)\n" "$name"
    sed 's/^/        stdout: /' "$STDOUT_TMP"
    FAIL=$((FAIL+1))
  fi
}

assert_path_state() {
  # name, present|missing, path
  local name="$1" expected="$2" target="$3"
  local actual="missing"
  if [ -e "$target" ]; then actual="present"; fi
  if [ "$actual" = "$expected" ]; then
    printf "  PASS  %s\n" "$name"
    PASS=$((PASS+1))
  else
    printf "  FAIL  %s (expected %s: %s)\n" "$name" "$expected" "$target"
    FAIL=$((FAIL+1))
  fi
}

run_stderr_lacks() {
  # name, hook, payload, forbidden_substring, [extra-env]
  local name="$1" hook="$2" payload="$3" needle="$4" extraenv="${5:-}"
  unset CLAUDE_PRIVACY_OK CLAUDE_ORCHESTRATOR CLAUDE_PROJECT_DIR
  if [ -n "$extraenv" ]; then
    printf '%s' "$payload" | env $extraenv node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  else
    printf '%s' "$payload" | node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  fi
  if grep -qF "$needle" "$STDERR_TMP"; then
    printf "  FAIL  %s (stderr must NOT contain: %s)\n" "$name" "$needle"
    sed 's/^/        stderr: /' "$STDERR_TMP"
    FAIL=$((FAIL+1))
  else
    printf "  PASS  %s\n" "$name"
    PASS=$((PASS+1))
  fi
}

run_stderr_contains() {
  # name, hook, payload, expected_substring, [extra-env]
  local name="$1" hook="$2" payload="$3" needle="$4" extraenv="${5:-}"
  unset CLAUDE_PRIVACY_OK CLAUDE_ORCHESTRATOR CLAUDE_PROJECT_DIR
  if [ -n "$extraenv" ]; then
    printf '%s' "$payload" | env $extraenv node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  else
    printf '%s' "$payload" | node "$hook" >"$STDOUT_TMP" 2>"$STDERR_TMP"
  fi
  if grep -qF "$needle" "$STDERR_TMP"; then
    printf "  PASS  %s\n" "$name"
    PASS=$((PASS+1))
  else
    printf "  FAIL  %s (stderr missing: %s)\n" "$name" "$needle"
    sed 's/^/        stderr: /' "$STDERR_TMP"
    FAIL=$((FAIL+1))
  fi
}

# ---------------- privacy-check.cjs ----------------
echo "privacy-check.cjs:"
run_exit "allows Read on SRS.md"            0 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"docs/SRS.md"}}'
run_exit "blocks Read on .env"              2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"./.env"}}'
run_exit "blocks Read on .env.local"        2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"./.env.local"}}'
run_exit "blocks Read on .env.production"   2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"app/.env.production"}}'
run_exit "allows Read on .env.example"      0 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"./.env.example"}}'
run_exit "allows Read on .env.template"     0 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"./.env.template"}}'
run_exit "blocks Glob on secrets/"          2 "$PRIVACY" '{"tool_name":"Glob","tool_input":{"path":"secrets/","pattern":"*.json"}}'
run_exit "blocks Read on .pem"              2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"keys/server.pem"}}'
run_exit "blocks Read on private/.../*.key" 2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"private/customer.key"}}'
run_exit "blocks Bash cat ~/.ssh/id_rsa"    2 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"cat ~/.ssh/id_rsa"}}'
run_exit "blocks Read on .ssh/config"       2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"./.ssh/config"}}'
run_exit "blocks Glob on .ssh"              2 "$PRIVACY" '{"tool_name":"Glob","tool_input":{"path":".ssh","pattern":"*"}}'
run_exit "allows Bash ssh -F .ssh/config"   0 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"ssh -F .ssh/config app01 uptime"}}'
run_exit "allows Bash rsync ssh config"     0 "$PRIVACY" "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rsync -e 'ssh -F .ssh/config' build.tgz app01:/tmp/build.tgz\"}}"
run_exit "blocks Bash cat .ssh/config"      2 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"cat .ssh/config"}}'
run_exit "blocks Bash ssh printenv"         2 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"ssh -F .ssh/config app01 printenv"}}'
run_exit "blocks Bash cat .netrc"           2 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"cat ~/.netrc"}}'
run_exit "blocks Read on ~/.kube/config"    2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"/Users/x/.kube/config"}}'
run_exit "blocks Read on .k8s/config"       2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":".k8s/config"}}'
run_exit "blocks Read on kubeconfig.yaml"   2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"deploy/kubeconfig.yaml"}}'
run_exit "blocks Read on .k8s secret file"  2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":".k8s/secrets.yaml"}}'
run_exit "allows Read on k8s manifest"      0 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":".k8s/deployment.yaml"}}'
run_exit "allows Bash kubectl kubeconfig"   0 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"kubectl --kubeconfig .k8s/config get pods -n app"}}'
run_exit "allows Bash KUBECONFIG env ref"   0 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"KUBECONFIG=.k8s/config kubectl get pods -n app"}}'
run_exit "blocks kubectl config view"       2 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"kubectl --kubeconfig .k8s/config config view --raw"}}'
run_exit "blocks Read on docker auth"       2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":".docker/config.json"}}'
run_exit "blocks Read on .aws/credentials"  2 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"/Users/x/.aws/credentials"}}'
run_exit "allows Bash git status"           0 "$PRIVACY" '{"tool_name":"Bash","tool_input":{"command":"git status"}}'
run_exit "allows MultiEdit on src/foo.ts"   0 "$PRIVACY" '{"tool_name":"MultiEdit","tool_input":{"file_path":"src/foo.ts"}}'
run_exit "ignores empty stdin"              0 "$PRIVACY" ''
run_exit "ignores malformed event JSON"     0 "$PRIVACY" 'not json at all'
run_exit "override CLAUDE_PRIVACY_OK=1"     0 "$PRIVACY" '{"tool_name":"Read","tool_input":{"file_path":"./.env"}}' "CLAUDE_PRIVACY_OK=1"

# ---------------- plan-update-validator.cjs ----------------
echo
echo "plan-update-validator.cjs:"

VALID='{"tool_name":"Write","tool_input":{"file_path":".worktrees/be-dev-T-042/plan-update.json","content":"{\"task_id\":\"T-042\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "valid be-dev update"              0 "$VALIDATOR" "$VALID"
VALID_NOTES='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-042\",\"track\":\"be+fe\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"fe-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\",\"notes\":\"contract frozen\"}"}}'
run_exit "valid with notes"                 0 "$VALIDATOR" "$VALID_NOTES"
run_exit "ignores Read tool"                0 "$VALIDATOR" '{"tool_name":"Read","tool_input":{"file_path":"plan-update.json"}}'
run_exit "ignores writes to other files"    0 "$VALIDATOR" '{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"hello"}}'
BAD_TRACK='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"backend\",\"from_status\":\"in-progress\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "rejects unknown track"            2 "$VALIDATOR" "$BAD_TRACK"
MISSING='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\"}"}}'
run_exit "rejects missing required fields"  2 "$VALIDATOR" "$MISSING"
BAD_STATUS='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"queued\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "rejects unknown from_status"      2 "$VALIDATOR" "$BAD_STATUS"
BAD_AGENT='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"done\",\"agent\":\"backend-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "rejects unknown agent"            2 "$VALIDATOR" "$BAD_AGENT"
UNKNOWN_FIELD='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\",\"foo\":\"bar\"}"}}'
run_exit "rejects unknown field"            2 "$VALIDATOR" "$UNKNOWN_FIELD"
BAD_TS='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"yesterday\"}"}}'
run_exit "rejects malformed timestamp"      2 "$VALIDATOR" "$BAD_TS"
BAD_JSON='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{this is not json}"}}'
run_exit "rejects non-JSON content"         2 "$VALIDATOR" "$BAD_JSON"
DESIGN_OK='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"fe\",\"from_status\":\"not-started\",\"to_status\":\"not-started\",\"agent\":\"ui-ux-designer\",\"timestamp\":\"2026-05-10T08:00:00Z\",\"design_sub_status\":\"design-ready-for-review\"}"}}'
run_exit "accepts design_sub_status"        0 "$VALIDATOR" "$DESIGN_OK"
DESIGN_BAD='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"fe\",\"from_status\":\"not-started\",\"to_status\":\"not-started\",\"agent\":\"ui-ux-designer\",\"timestamp\":\"2026-05-10T08:00:00Z\",\"design_sub_status\":\"design-pending\"}"}}'
run_exit "rejects bad design_sub_status"    2 "$VALIDATOR" "$DESIGN_BAD"
run_exit "ignores empty stdin"              0 "$VALIDATOR" ''
run_exit "ignores malformed event JSON"     0 "$VALIDATOR" 'not json'

# --- state-machine transition enforcement (Bug 1 fix) ---
# Legal transitions
TRANS_RDY_DEPLOY='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"ready-for-deploy\",\"to_status\":\"in-test\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"devops\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "legal: ready-for-deploy → in-test"          0 "$VALIDATOR" "$TRANS_RDY_DEPLOY"
TRANS_IN_TEST_DONE='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "legal: in-test → done"                       0 "$VALIDATOR" "$TRANS_IN_TEST_DONE"
TRANS_NOTSTARTED_IP='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"fe\",\"from_status\":\"not-started\",\"to_status\":\"in-progress\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "legal: not-started → in-progress"            0 "$VALIDATOR" "$TRANS_NOTSTARTED_IP"
TRANS_FAILED_IP='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"failed\",\"to_status\":\"in-progress\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "legal: failed → in-progress (orchestrator re-dispatch)" 0 "$VALIDATOR" "$TRANS_FAILED_IP"
TRANS_BLOCKED_IP='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"blocked\",\"to_status\":\"in-progress\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "legal: blocked → in-progress (orchestrator re-dispatch)" 0 "$VALIDATOR" "$TRANS_BLOCKED_IP"
TRANS_DONE_DEPR='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"done\",\"to_status\":\"done-deprecated\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "legal: done → done-deprecated"               0 "$VALIDATOR" "$TRANS_DONE_DEPR"
# Identity transition (design_sub_status-only update)
TRANS_IDENTITY='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"fe\",\"from_status\":\"in-progress\",\"to_status\":\"in-progress\",\"agent\":\"ui-ux-designer\",\"timestamp\":\"2026-05-10T08:00:00Z\",\"design_sub_status\":\"design-ready-for-review\"}"}}'
run_exit "legal: identity transition (in-progress → in-progress)" 0 "$VALIDATOR" "$TRANS_IDENTITY"

# Illegal transitions — the core of Bug 1
ILLEGAL_RFD_DONE='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"ready-for-deploy\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"devops\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "blocks: ready-for-deploy → done (skip in-test)"  2 "$VALIDATOR" "$ILLEGAL_RFD_DONE"
ILLEGAL_IP_DONE='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "blocks: in-progress → done (skip ready-for-deploy)" 2 "$VALIDATOR" "$ILLEGAL_IP_DONE"
ILLEGAL_DONE_IP='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"done\",\"to_status\":\"in-progress\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "blocks: done → in-progress (reverse)"         2 "$VALIDATOR" "$ILLEGAL_DONE_IP"
ILLEGAL_IP_INTEST='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"in-test\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "blocks: in-progress → in-test (skip ready-for-deploy)" 2 "$VALIDATOR" "$ILLEGAL_IP_INTEST"
# Terminal states
ILLEGAL_DEPR_IP='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"done-deprecated\",\"to_status\":\"in-progress\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "blocks: done-deprecated → in-progress (terminal)" 2 "$VALIDATOR" "$ILLEGAL_DEPR_IP"
ILLEGAL_CANCEL_IP='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"cancelled\",\"to_status\":\"in-progress\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "blocks: cancelled → in-progress (terminal)"   2 "$VALIDATOR" "$ILLEGAL_CANCEL_IP"

# --- agent authority check (Bug 5 fix) ---
# Authorized transitions: correct agent for the correct transition

# be-dev can propose in-progress → ready-for-deploy (dev completes work)
AUTH_BEDEV_RFD='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: be-dev proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_BEDEV_RFD"

# fe-dev can also propose in-progress → ready-for-deploy
AUTH_FEDEV_RFD='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"fe\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"fe-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: fe-dev proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_FEDEV_RFD"

# Every WORKING role owns an in-progress stage on its own tasks and must be able
# to exit it. This edge was restricted to be-dev/fe-dev, which left 7 of the 9
# roles with no legal forward transition out of the one stage they own -- a
# dispatch could finish correctly and have no honest way to say so. The project's
# own history contradicted the rule: 44 qa, 25 infra, 3 design and 1 ba task had
# reached `done`, and every one of them traversed this edge.
AUTH_RFD_DEVOPS='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"infra\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"devops\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: devops proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_DEVOPS"
AUTH_RFD_QA_AUTHOR='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"qa\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"qa-author\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: qa-author proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_QA_AUTHOR"
AUTH_RFD_QA_EXEC='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"qa\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: qa-exec proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_QA_EXEC"
AUTH_RFD_BA='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"ba\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"ba\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: ba proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_BA"
AUTH_RFD_SA='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"sa\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"sa\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: sa proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_SA"
AUTH_RFD_TL='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"tl\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"tl\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: tl proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_TL"
AUTH_RFD_UI_UX_DESIGNER='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"fe\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"ui-ux-designer\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: ui-ux-designer proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_UI_UX_DESIGNER"
AUTH_RFD_ORCHESTRATOR='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"qa\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"docs/x.md\"],\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: orchestrator proposes in-progress → ready-for-deploy (allowed)" 0 "$VALIDATOR" "$AUTH_RFD_ORCHESTRATOR"

# The edges that still protect the FR-022 class are untouched: a build must have
# been deployed, and QA must have run. Those are where a DIFFERENT gate executed.
AUTH_RFD_IT_WRONG='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"ready-for-deploy\",\"to_status\":\"in-test\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-author\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: still blocks non-devops proposing ready-for-deploy → in-test" 2 "$VALIDATOR" "$AUTH_RFD_IT_WRONG"

# devops can propose ready-for-deploy → in-test (deployment)
AUTH_DEVOPS_IT='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"ready-for-deploy\",\"to_status\":\"in-test\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"devops\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: devops proposes ready-for-deploy → in-test (allowed)" 0 "$VALIDATOR" "$AUTH_DEVOPS_IT"

# qa-exec can propose in-test → done (QA pass)
AUTH_QA_DONE='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-900\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: qa-exec proposes in-test → done (allowed)" 0 "$VALIDATOR" "$AUTH_QA_DONE" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-gate"

# qa-exec can propose in-test → failed (QA fail)
AUTH_QA_FAILED='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"failed\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: qa-exec proposes in-test → failed (allowed)" 0 "$VALIDATOR" "$AUTH_QA_FAILED"

# orchestrator can propose done → done-deprecated (iteration deprecation)
AUTH_ORCH_DEPR='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"done\",\"to_status\":\"done-deprecated\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: orchestrator proposes done → done-deprecated (allowed)" 0 "$VALIDATOR" "$AUTH_ORCH_DEPR"

# orchestrator can propose not-started → cancelled
AUTH_ORCH_CANCEL='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"not-started\",\"to_status\":\"cancelled\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: orchestrator proposes not-started → cancelled (allowed)" 0 "$VALIDATOR" "$AUTH_ORCH_CANCEL"

# orchestrator can propose blocked → in-progress (re-dispatch after blocker)
AUTH_ORCH_UNBLOCK='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"blocked\",\"to_status\":\"in-progress\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: orchestrator proposes blocked → in-progress (allowed)" 0 "$VALIDATOR" "$AUTH_ORCH_UNBLOCK"

# orchestrator can propose failed → in-progress (re-dispatch after failure)
AUTH_ORCH_REDISPATCH='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"failed\",\"to_status\":\"in-progress\",\"agent\":\"orchestrator\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: orchestrator proposes failed → in-progress (allowed)" 0 "$VALIDATOR" "$AUTH_ORCH_REDISPATCH"

# --- Unauthorized transitions: wrong agent for the transition ---

# be-dev cannot propose in-test → done (that's QA-Exec's authority)
AUTH_BEDEV_DONE='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-900\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: blocks be-dev proposing in-test → done" 2 "$VALIDATOR" "$AUTH_BEDEV_DONE" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-gate"

# be-dev cannot propose ready-for-deploy → in-test (that's DevOps's authority)
AUTH_BEDEV_INTEST='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"ready-for-deploy\",\"to_status\":\"in-test\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: blocks be-dev proposing ready-for-deploy → in-test" 2 "$VALIDATOR" "$AUTH_BEDEV_INTEST"

# be-dev cannot propose in-test → failed (that's QA-Exec's authority)
AUTH_BEDEV_FAIL='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"failed\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: blocks be-dev proposing in-test → failed" 2 "$VALIDATOR" "$AUTH_BEDEV_FAIL"

# be-dev cannot propose done → done-deprecated (that's Orchestrator's authority)
AUTH_BEDEV_DEPR='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"done\",\"to_status\":\"done-deprecated\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: blocks be-dev proposing done → done-deprecated" 2 "$VALIDATOR" "$AUTH_BEDEV_DEPR"

# be-dev cannot propose not-started → cancelled (only Orchestrator can cancel)
AUTH_BEDEV_CANCEL='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"not-started\",\"to_status\":\"cancelled\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: blocks be-dev proposing not-started → cancelled" 2 "$VALIDATOR" "$AUTH_BEDEV_CANCEL"

# be-dev cannot propose blocked → in-progress (re-dispatch is Orchestrator-only)
AUTH_BEDEV_UNBLOCK='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"blocked\",\"to_status\":\"in-progress\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: blocks be-dev proposing blocked → in-progress" 2 "$VALIDATOR" "$AUTH_BEDEV_UNBLOCK"

# fe-dev cannot propose in-progress → ready-for-deploy on a be track (track mismatch is not Bug 5's scope, but authority is)
AUTH_FEDEV_BE_RFD='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"fe-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: fe-dev proposing in-progress → ready-for-deploy is allowed (authority is role-based, not track-based)" 0 "$VALIDATOR" "$AUTH_FEDEV_BE_RFD"

# Identity transition (from === to) bypasses authority check — design_sub_status update
AUTH_DESIGN_IDENTITY='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"fe\",\"from_status\":\"in-progress\",\"to_status\":\"in-progress\",\"agent\":\"ui-ux-designer\",\"timestamp\":\"2026-05-10T08:00:00Z\",\"design_sub_status\":\"design-ready-for-review\"}"}}'
run_exit "authority: identity transition bypasses authority check" 0 "$VALIDATOR" "$AUTH_DESIGN_IDENTITY"

# Open-authority transition: any agent can propose not-started → in-progress
AUTH_BA_START='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-1\",\"track\":\"be\",\"from_status\":\"not-started\",\"to_status\":\"in-progress\",\"agent\":\"ba\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "authority: ba can propose not-started → in-progress (open authority)" 0 "$VALIDATOR" "$AUTH_BA_START"

# --- required-artifact gate before "done" (Bug 2 fix) ---
# Set up fixture: task file with linked artifacts + deploy/QA reports on disk
mkdir -p "$FIX_ROOT/artifact-gate/docs/plan/phase-01-test/tasks"
mkdir -p "$FIX_ROOT/artifact-gate/docs/deploy-reports"
mkdir -p "$FIX_ROOT/artifact-gate/docs/qa-reports"
cat > "$FIX_ROOT/artifact-gate/docs/plan/phase-01-test/tasks/T-900.md" <<'EOF'
# T-900 — Test task for artifact gate

- Phase: phase-01-test/
- Track: be
- Status: in-test
- DoD: Works

## Status history

| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |

## Linked artifacts

- Deploy report: docs/deploy-reports/T-900.md
- QA report: docs/qa-reports/T-900.md
EOF
cat > "$FIX_ROOT/artifact-gate/docs/deploy-reports/T-900.md" <<'EOF'
# Deploy Report T-900
EOF
cat > "$FIX_ROOT/artifact-gate/docs/qa-reports/T-900.md" <<'EOF'
# QA Report T-900
EOF

# Task file with artifacts but QA report missing
mkdir -p "$FIX_ROOT/artifact-missing-qa/docs/plan/phase-01-test/tasks"
mkdir -p "$FIX_ROOT/artifact-missing-qa/docs/deploy-reports"
cp "$FIX_ROOT/artifact-gate/docs/plan/phase-01-test/tasks/T-900.md" \
   "$FIX_ROOT/artifact-missing-qa/docs/plan/phase-01-test/tasks/T-900.md"
cp "$FIX_ROOT/artifact-gate/docs/deploy-reports/T-900.md" \
   "$FIX_ROOT/artifact-missing-qa/docs/deploy-reports/T-900.md"
# No qa-reports/T-900.md — intentionally missing

# Task file with artifacts but deploy report missing
mkdir -p "$FIX_ROOT/artifact-missing-deploy/docs/plan/phase-01-test/tasks"
mkdir -p "$FIX_ROOT/artifact-missing-deploy/docs/qa-reports"
cp "$FIX_ROOT/artifact-gate/docs/plan/phase-01-test/tasks/T-900.md" \
   "$FIX_ROOT/artifact-missing-deploy/docs/plan/phase-01-test/tasks/T-900.md"
cp "$FIX_ROOT/artifact-gate/docs/qa-reports/T-900.md" \
   "$FIX_ROOT/artifact-missing-deploy/docs/qa-reports/T-900.md"
# No deploy-reports/T-900.md — intentionally missing

# Both artifacts missing
mkdir -p "$FIX_ROOT/artifact-missing-both/docs/plan/phase-01-test/tasks"
cp "$FIX_ROOT/artifact-gate/docs/plan/phase-01-test/tasks/T-900.md" \
   "$FIX_ROOT/artifact-missing-both/docs/plan/phase-01-test/tasks/T-900.md"
# No deploy-reports or qa-reports at all

# Task file with no Linked artifacts section (edge case — no reports declared)
mkdir -p "$FIX_ROOT/artifact-no-section/docs/plan/phase-01-test/tasks"
cat > "$FIX_ROOT/artifact-no-section/docs/plan/phase-01-test/tasks/T-900.md" <<'EOF'
# T-900 — No artifacts section

- Phase: phase-01-test/
- Track: be
- Status: in-test

## Status history

| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |
EOF

# Task file with "(when ready)" suffix — still a valid path reference
mkdir -p "$FIX_ROOT/artifact-when-ready/docs/plan/phase-01-test/tasks"
mkdir -p "$FIX_ROOT/artifact-when-ready/docs/deploy-reports"
mkdir -p "$FIX_ROOT/artifact-when-ready/docs/qa-reports"
cat > "$FIX_ROOT/artifact-when-ready/docs/plan/phase-01-test/tasks/T-900.md" <<'EOF'
# T-900 — When-ready suffix

- Phase: phase-01-test/
- Track: be
- Status: in-test

## Status history

| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |

## Linked artifacts

- Deploy report: docs/deploy-reports/T-900.md (when ready)
- QA report: docs/qa-reports/T-900.md (when ready)
EOF
cat > "$FIX_ROOT/artifact-when-ready/docs/deploy-reports/T-900.md" <<'EOF'
# Deploy Report T-900
EOF
cat > "$FIX_ROOT/artifact-when-ready/docs/qa-reports/T-900.md" <<'EOF'
# QA Report T-900
EOF

DONE_BOTH_PRESENT='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-900\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
DONE_QA_MISSING='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-900\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
DONE_DEPLOY_MISSING='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-900\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
DONE_BOTH_MISSING='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-900\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
# Non-done transitions should not trigger artifact check
IP_TO_RFD='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-900\",\"track\":\"be\",\"from_status\":\"in-progress\",\"to_status\":\"ready-for-deploy\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"be-dev\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'

run_exit "artifact gate: allows done when both reports exist" \
    0 "$VALIDATOR" "$DONE_BOTH_PRESENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-gate"
run_exit "artifact gate: blocks done when QA report missing" \
    2 "$VALIDATOR" "$DONE_QA_MISSING" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-missing-qa"
run_exit "artifact gate: blocks done when deploy report missing" \
    2 "$VALIDATOR" "$DONE_DEPLOY_MISSING" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-missing-deploy"
run_exit "artifact gate: blocks done when both reports missing" \
    2 "$VALIDATOR" "$DONE_BOTH_MISSING" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-missing-both"
# Non-done transitions skip artifact check entirely (even if reports are missing)
run_exit "artifact gate: non-done transition skips artifact check" \
    0 "$VALIDATOR" "$IP_TO_RFD" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-missing-both"
# No Linked artifacts section — no reports declared, so gate passes (fail-open for absent declarations)
run_exit "artifact gate: passes when task has no Linked artifacts section" \
    0 "$VALIDATOR" "$DONE_BOTH_PRESENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-no-section"
# "(when ready)" suffix — path still extracted, files present
run_exit "artifact gate: allows done with (when ready) suffix when files exist" \
    0 "$VALIDATOR" "$DONE_BOTH_PRESENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-when-ready"
# Unknown task_id — no task file found, fail-open
DONE_UNKNOWN='{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{\"task_id\":\"T-999\",\"track\":\"be\",\"from_status\":\"in-test\",\"to_status\":\"done\",\"artifacts\":[\"backend/src/handler.js\"],\"agent\":\"qa-exec\",\"timestamp\":\"2026-05-10T08:00:00Z\"}"}}'
run_exit "artifact gate: fail-open when task file not found" \
    0 "$VALIDATOR" "$DONE_UNKNOWN" "CLAUDE_PROJECT_DIR=$FIX_ROOT/artifact-missing-both"

# ISSUE-136 / ISSUE-251 — the Linked-artifacts line is parsed for what it MEANS.
# The old parser took the first whitespace token verbatim: a backticked path kept
# its backticks and never resolved (blocked a clean PASS); `N/A` was checked as a
# file named "N/A" (the HONEST declaration failed while omitting the line passed);
# a bold label or a plural "QA reports:" never matched, so the gate silently
# checked NOTHING. Each case below states what the line says and what must happen.
# la_case <name> <expected-exit> <files-to-create (space-separated)> <linked-artifacts lines...>
la_case() {
  local name="$1" exp="$2" files="$3"; shift 3
  local d="$FIX_ROOT/la-$(printf '%s' "$name" | tr -c 'a-zA-Z0-9' '-')"
  mkdir -p "$d/docs/plan/phase-01-test/tasks"
  { printf '# T-900\n\n- Phase: phase-01-test/\n- Track: be\n- Status: in-test\n\n## Linked artifacts\n\n'
    for l in "$@"; do printf '%s\n' "$l"; done
    printf '\n## Notes\n\n- none\n'; } > "$d/docs/plan/phase-01-test/tasks/T-900.md"
  for f in $files; do mkdir -p "$d/$(dirname "$f")"; echo "# report" > "$d/$f"; done
  run_exit "linked-artifacts: $name" "$exp" "$VALIDATOR" "$DONE_BOTH_PRESENT" "CLAUDE_PROJECT_DIR=$d"
}
R_D=docs/deploy-reports/T-900.md; R_Q=docs/qa-reports/T-900.md
la_case "backticked paths that exist pass (ISSUE-136)" 0 "$R_D $R_Q" \
  '- Deploy report: `docs/deploy-reports/T-900.md` (when ready).' '- QA report: `docs/qa-reports/T-900.md` (when ready).'
la_case "N/A deploy report is a declared absence (ISSUE-251)" 0 "$R_Q" \
  '- Deploy report: N/A (FE ships with the mobile app build; no deployment).' '- QA report: `docs/qa-reports/T-900.md`'
la_case "backticked bold N/A is a declared absence" 0 "$R_Q" \
  '- **Deploy report:** `N/A` — client-only task' '- QA report: docs/qa-reports/T-900.md'
la_case "N/A does not excuse a missing QA report" 2 "" \
  '- Deploy report: N/A (client only)' '- QA report: `docs/qa-reports/T-900.md`'
la_case "bold label is checked, not skipped (missing report blocks)" 2 "$R_D" \
  '- **Deploy report:** `docs/deploy-reports/T-900.md`' '- **QA report:** `docs/qa-reports/T-900.md`'
la_case "bold label with both reports present passes" 0 "$R_D $R_Q" \
  '- **Deploy report:** `docs/deploy-reports/T-900.md` with the rollout status' '- **QA report:** `docs/qa-reports/T-900.md`'
la_case "plural QA reports: every listed path is checked" 2 "$R_D docs/qa-reports/T-901.md" \
  '- Deploy report: docs/deploy-reports/T-900.md' '- QA reports: `docs/qa-reports/T-901.md` + `docs/qa-reports/T-902.md` (execution verdicts)'
la_case "plural QA reports all present passes" 0 "$R_D docs/qa-reports/T-901.md docs/qa-reports/T-902.md" \
  '- Deploy report: docs/deploy-reports/T-900.md' '- QA reports: `docs/qa-reports/T-901.md` + `docs/qa-reports/T-902.md` (execution verdicts)'
la_case "a non-path non-N/A value (_pending_) blocks, never passes silently" 2 "$R_Q" \
  '- Deploy report: _pending_' '- QA report: docs/qa-reports/T-900.md'
la_case "an unfilled <placeholder> path blocks" 2 "$R_Q" \
  '- Deploy report (written by this task): `docs/deploy-reports/<task-id-or-date>.md`.' '- QA report: docs/qa-reports/T-900.md'
LA_BLOCK="$(ls -d "$FIX_ROOT"/la-a-non-path-non-N-A-value* | head -1)"
run_stderr_contains "linked-artifacts: _pending_ block says how to declare absence" "$VALIDATOR" "$DONE_BOTH_PRESENT" "N/A (<reason>)" "CLAUDE_PROJECT_DIR=$LA_BLOCK"

# ---------------- srs-status-guard.cjs ----------------
echo
echo "srs-status-guard.cjs:"
mkdir -p "$FIX_ROOT/srs-signed/docs" "$FIX_ROOT/srs-review/docs" "$FIX_ROOT/srs-draft/docs" "$FIX_ROOT/srs-missing"
cat > "$FIX_ROOT/srs-signed/docs/SRS.md" <<EOF
Status: Signed-off
Last-Updated: 2026-04-15
Signed-off-by: BA

# SRS body...
EOF
cat > "$FIX_ROOT/srs-review/docs/SRS.md" <<EOF
Status: In-Review
Last-Updated: 2026-05-01
Signed-off-by:

# SRS body...
EOF
cat > "$FIX_ROOT/srs-draft/docs/SRS.md" <<EOF
Status: Draft
Last-Updated: 2026-05-08
EOF

run_stdout_silent "silent when Signed-off" "$SRS_GUARD" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-signed"
run_stdout_contains "warns on In-Review"   "$SRS_GUARD" '{}' "SRS Status: In-Review" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-review"
run_stdout_contains "warns on Draft"       "$SRS_GUARD" '{}' "SRS Status: Draft"     "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-draft"
run_stdout_contains "warns when missing"   "$SRS_GUARD" '{}' "docs/SRS.md not found" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-missing"
run_exit "always exits 0 (UserPromptSubmit)" 0 "$SRS_GUARD" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-review"

# ---------------- open-issues-triage-gate.cjs ----------------
echo
echo "open-issues-triage-gate.cjs:"
mkdir -p "$FIX_ROOT/oi-clean/docs" "$FIX_ROOT/oi-open/docs" "$FIX_ROOT/oi-resolved/docs" "$FIX_ROOT/oi-missing"

cat > "$FIX_ROOT/oi-clean/docs/open-issues.md" <<EOF
# Open Issues
EOF

cat > "$FIX_ROOT/oi-open/docs/open-issues.md" <<EOF
# Open Issues

### ISSUE-001 — Missing API design for /payments
- Date: 2026-05-08T10:00:00Z
- Raised by: tl
- Track: be
- Severity: medium
- State: open

### ISSUE-002 — Figma version drift
- Date: 2026-05-09T11:00:00Z
- Raised by: fe-dev
- Track: fe
- Severity: high
- State: open

### ISSUE-003 — Old typo
- Date: 2026-05-01T10:00:00Z
- State: resolved
EOF

cat > "$FIX_ROOT/oi-resolved/docs/open-issues.md" <<EOF
# Open Issues

### ISSUE-001 — Old issue
- State: resolved

### ISSUE-002 — Another
- State: deferred
EOF

run_stdout_silent  "silent when no open"     "$OI_GATE" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/oi-clean"
run_stdout_contains "lists open issue IDs"   "$OI_GATE" '{}' "ISSUE-001, ISSUE-002"  "CLAUDE_PROJECT_DIR=$FIX_ROOT/oi-open"
run_stdout_contains "cites §6 rule"          "$OI_GATE" '{}' "Per CLAUDE.md §6"      "CLAUDE_PROJECT_DIR=$FIX_ROOT/oi-open"
run_stdout_silent  "silent when all triaged" "$OI_GATE" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/oi-resolved"
run_stdout_silent  "silent when file missing" "$OI_GATE" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/oi-missing"
run_exit "always exits 0 (UserPromptSubmit)" 0 "$OI_GATE" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/oi-open"

# ---------------- master-plan-write-guard.cjs ----------------
echo
echo "master-plan-write-guard.cjs:"

# New semantics (path-based detection):
#   - docs/plan/ from main repo (no .worktrees/ segment) → Orchestrator context → ALLOW
#   - docs/plan/ inside .worktrees/<role>-<task-id>/      → sub-agent context   → BLOCK
#   - CLAUDE_ALLOW_PLAN_WRITE=1                           → escape hatch        → ALLOW
# The legacy CLAUDE_ORCHESTRATOR=1 env var no longer affects this hook.

# === Allow cases (Orchestrator context = default, no env, main-repo docs/plan/) ===
run_exit "allows Orchestrator Write on docs/plan/master-plan.md"  0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"x"}}'
run_exit "allows Orchestrator Write on phase.md"                  0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-01-foundation/phase.md","content":"x"}}'
run_exit "allows Orchestrator Write on task file"                 0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-01-foundation/tasks/T-001.md","content":"x"}}'
run_exit "allows Orchestrator Write on absolute main-repo path"   0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"/repo/docs/plan/master-plan.md","content":"x"}}'
run_exit "allows Orchestrator Edit on docs/plan/master-plan.md"   0 "$MP_GUARD" '{"tool_name":"Edit","tool_input":{"file_path":"docs/plan/master-plan.md","old_string":"a","new_string":"b"}}'
run_exit "allows Orchestrator MultiEdit"                          0 "$MP_GUARD" '{"tool_name":"MultiEdit","tool_input":{"file_path":"docs/plan/master-plan.md"}}'

# === Block cases (sub-agent attempting to write docs/plan/ inside its worktree) ===
run_exit "blocks sub-agent Write to .worktrees/ docs/plan/master-plan.md"  2 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":".worktrees/be-dev-T-001/docs/plan/master-plan.md","content":"x"}}'
run_exit "blocks sub-agent Write to .worktrees/ phase.md"                  2 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":".worktrees/tl-T-002/docs/plan/phase-01-foundation/phase.md","content":"x"}}'
run_exit "blocks sub-agent Write to .worktrees/ task file"                 2 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":".worktrees/be-dev-T-003/docs/plan/phase-01-foundation/tasks/T-001.md","content":"x"}}'
run_exit "blocks sub-agent Edit in worktree"                               2 "$MP_GUARD" '{"tool_name":"Edit","tool_input":{"file_path":".worktrees/fe-dev-T-004/docs/plan/master-plan.md","old_string":"a","new_string":"b"}}'
run_exit "blocks sub-agent absolute worktree path"                         2 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"/repo/.worktrees/be-dev-T-005/docs/plan/master-plan.md","content":"x"}}'

# === Non-plan-file writes always pass through ===
run_exit "allows Write on other docs"                       0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"x"}}'
run_exit "allows Write on docs/test-cases"                  0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"docs/test-cases/by-us/US-001/functional.md","content":"x"}}'
run_exit "allows Write on plan-update.json"                 0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"plan-update.json","content":"{}"}}'
run_exit "allows Write on .worktrees/ plan-update.json"     0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":".worktrees/be-dev-T-001/plan-update.json","content":"{}"}}'
run_exit "ignores Read tool"                                0 "$MP_GUARD" '{"tool_name":"Read","tool_input":{"file_path":"docs/plan/master-plan.md"}}'

# === Escape hatch ===
run_exit "escape hatch CLAUDE_ALLOW_PLAN_WRITE=1 unblocks sub-agent"  0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":".worktrees/be-dev-T-001/docs/plan/master-plan.md","content":"x"}}' "CLAUDE_ALLOW_PLAN_WRITE=1"

# === Legacy env var no longer enables/disables this hook ===
run_exit "legacy CLAUDE_ORCHESTRATOR=1 does NOT unblock sub-agent"    2 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":".worktrees/be-dev-T-001/docs/plan/master-plan.md","content":"x"}}' ""
run_exit "legacy CLAUDE_ORCHESTRATOR not-set: main-repo still allowed" 0 "$MP_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"x"}}'

# === Robustness ===
run_exit "ignores empty stdin"                              0 "$MP_GUARD" ''
run_exit "ignores malformed event JSON"                     0 "$MP_GUARD" 'nope'

# ---------------- plan-consistency-validator.cjs ----------------
echo
echo "plan-consistency-validator.cjs:"

# --- Fixtures for master-plan ↔ phase.md consistency ---

# Consistent: master-plan says done 2/2, phase.md has 2 done tasks
mkdir -p "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/tasks"
cat > "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/phase.md" <<'EOF'
# Phase 01 — Foundation

- Status: done
- Phase folder: phase-01-foundation/

## Tasks

| Task | Track | Status | DoD link | Design sub-status |
|---|---|---|---|---|
| T-001 | be | done | tasks/T-001.md | — |
| T-002 | be | done | tasks/T-002.md | — |
EOF
cat > "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/tasks/T-001.md" <<'EOF'
# T-001 — Task one

- Status: done

## Status history
| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |
| 2026-05-10T09:00:00Z | not-started | done | qa-exec | Done |
EOF
cat > "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/tasks/T-002.md" <<'EOF'
# T-002 — Task two

- Status: done

## Status history
| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |
| 2026-05-10T09:00:00Z | not-started | done | qa-exec | Done |
EOF

MP_CONSISTENT='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"# Master Plan\n\n## Phases\n\n| Phase | Folder | Status | Tasks | Notes |\n|---|---|---|---|---|\n| 01 — Foundation | phase-01-foundation/ | done | 2/2 done | — |\n"}}'

# Mature-plan compatibility: a phase with only terminal tasks, including a
# historical failed task, may be closed as done-with-caveat.
mkdir -p "$FIX_ROOT/pc-done-with-caveat/docs/plan/phase-11-legacy/tasks"
cat > "$FIX_ROOT/pc-done-with-caveat/docs/plan/phase-11-legacy/phase.md" <<'EOF'
# Phase 11 — Legacy

- Status: done-with-caveat

## Tasks

| Task | Track | Status | DoD link |
|---|---|---|---|
| T-110 | be | **done** | tasks/T-110.md |
| T-111 | qa | **failed** | tasks/T-111.md |
EOF

MP_DONE_WITH_CAVEAT='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"# Master Plan\n\n## Phases\n\n| Phase | Folder | Status | Tasks | Notes |\n|---|---|---|---|---|\n| 11 — Legacy | `phase-11-legacy/` | **done-with-caveat** | **1/2 done** | Historical QA caveat |\n"}}'

# Markdown emphasis is presentation only and must not change schema values.
MP_BOLD_CONSISTENT='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"# Master Plan\n\n## Phases\n\n| Phase | Folder | Status | Tasks | Notes |\n|---|---|---|---|---|\n| 01 — Foundation | **phase-01-foundation/** | **done** | **2/2 done** | — |\n"}}'

# Inconsistent: master-plan says done 2/2, but phase.md has 1 done + 1 ready-for-deploy
mkdir -p "$FIX_ROOT/pc-inconsistent-status/docs/plan/phase-01-foundation/tasks"
cp "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/tasks/T-001.md" \
   "$FIX_ROOT/pc-inconsistent-status/docs/plan/phase-01-foundation/tasks/T-001.md"
cat > "$FIX_ROOT/pc-inconsistent-status/docs/plan/phase-01-foundation/tasks/T-002.md" <<'EOF'
# T-002 — Task two

- Status: ready-for-deploy

## Status history
| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |
| 2026-05-10T09:00:00Z | not-started | ready-for-deploy | be-dev | Ready |
EOF
cat > "$FIX_ROOT/pc-inconsistent-status/docs/plan/phase-01-foundation/phase.md" <<'EOF'
# Phase 01 — Foundation

- Status: in-progress
- Phase folder: phase-01-foundation/

## Tasks

| Task | Track | Status | DoD link | Design sub-status |
|---|---|---|---|---|
| T-001 | be | done | tasks/T-001.md | — |
| T-002 | be | ready-for-deploy | tasks/T-002.md | — |
EOF

MP_INCONSISTENT_STATUS='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"# Master Plan\n\n## Phases\n\n| Phase | Folder | Status | Tasks | Notes |\n|---|---|---|---|---|\n| 01 — Foundation | phase-01-foundation/ | done | 2/2 done | — |\n"}}'

# Inconsistent: master-plan says 2/2 done, but phase.md has 2 not-started tasks
mkdir -p "$FIX_ROOT/pc-inconsistent-count/docs/plan/phase-01-foundation/tasks"
cat > "$FIX_ROOT/pc-inconsistent-count/docs/plan/phase-01-foundation/tasks/T-001.md" <<'EOF'
# T-001 — Task one

- Status: not-started

## Status history
| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |
EOF
cat > "$FIX_ROOT/pc-inconsistent-count/docs/plan/phase-01-foundation/tasks/T-002.md" <<'EOF'
# T-002 — Task two

- Status: not-started

## Status history
| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |
EOF
cat > "$FIX_ROOT/pc-inconsistent-count/docs/plan/phase-01-foundation/phase.md" <<'EOF'
# Phase 01 — Foundation

- Status: not-started
- Phase folder: phase-01-foundation/

## Tasks

| Task | Track | Status | DoD link | Design sub-status |
|---|---|---|---|---|
| T-001 | be | not-started | tasks/T-001.md | — |
| T-002 | be | not-started | tasks/T-002.md | — |
EOF

MP_INCONSISTENT_COUNT='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"# Master Plan\n\n## Phases\n\n| Phase | Folder | Status | Tasks | Notes |\n|---|---|---|---|---|\n| 01 — Foundation | phase-01-foundation/ | done | 2/2 done | — |\n"}}'

# --- Fixtures for phase.md ↔ T-NNN.md consistency ---

# Consistent phase write: phase.md says T-001 done, T-001.md says done
# Lists BOTH task files on disk. It used to list only T-001 while T-002.md
# existed — an orphan the validator could not see before ISSUE-282.
PHASE_CONSISTENT='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-01-foundation/phase.md","content":"# Phase 01 — Foundation\n\n- Status: done\n\n## Tasks\n\n| Task | Track | Status | DoD link |\n|---|---|---|---|\n| T-001 | be | done | tasks/T-001.md |\n| T-002 | be | done | tasks/T-002.md |\n"}}'

# Inconsistent phase write: phase.md says T-001 done, but T-001.md says in-progress
mkdir -p "$FIX_ROOT/pc-phase-task-mismatch/docs/plan/phase-01-foundation/tasks"
cat > "$FIX_ROOT/pc-phase-task-mismatch/docs/plan/phase-01-foundation/tasks/T-001.md" <<'EOF'
# T-001 — Task one

- Status: in-progress

## Status history
| Timestamp | From | To | Agent | Notes |
|---|---|---|---|---|
| 2026-05-10T08:00:00Z | — | not-started | tl | Created |
| 2026-05-10T09:00:00Z | not-started | in-progress | be-dev | Started |
EOF

PHASE_INCONSISTENT='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-01-foundation/phase.md","content":"# Phase 01 — Foundation\n\n- Status: done\n\n## Tasks\n\n| Task | Track | Status | DoD link |\n|---|---|---|---|\n| T-001 | be | done | tasks/T-001.md |\n"}}'

# Sub-agent context (path inside .worktrees/) — validator skips; write-guard handles separately.
run_exit "consistency: skips sub-agent worktree writes (write-guard handles separately)" \
    0 "$PLAN_CONSISTENCY" '{"tool_name":"Write","tool_input":{"file_path":".worktrees/be-dev-T-001/docs/plan/master-plan.md","content":"x"}}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-consistent"

# Master-plan consistency tests (path-based detection — no env var needed)
run_exit "consistency: allows master-plan when consistent with phase" \
    0 "$PLAN_CONSISTENCY" "$MP_CONSISTENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-consistent"
run_exit "consistency: allows terminal done-with-caveat phase" \
    0 "$PLAN_CONSISTENCY" "$MP_DONE_WITH_CAVEAT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-done-with-caveat"
run_exit "consistency: ignores Markdown wrappers in plan tables" \
    0 "$PLAN_CONSISTENCY" "$MP_BOLD_CONSISTENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-consistent"
run_exit "consistency: blocks master-plan when phase status disagrees" \
    2 "$PLAN_CONSISTENCY" "$MP_INCONSISTENT_STATUS" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-inconsistent-status"
run_exit "consistency: blocks master-plan when task count disagrees" \
    2 "$PLAN_CONSISTENCY" "$MP_INCONSISTENT_COUNT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-inconsistent-count"

# Phase ↔ task consistency tests
run_exit "consistency: allows phase.md when task statuses match" \
    0 "$PLAN_CONSISTENCY" "$PHASE_CONSISTENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-consistent"
run_exit "consistency: blocks phase.md when task file status disagrees" \
    2 "$PLAN_CONSISTENCY" "$PHASE_INCONSISTENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-phase-task-mismatch"

# Non-plan-file writes pass through
run_exit "consistency: ignores writes to non-plan files" \
    0 "$PLAN_CONSISTENCY" '{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"hello"}}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-consistent"
run_exit "consistency: ignores Read tool" \
    0 "$PLAN_CONSISTENCY" '{"tool_name":"Read","tool_input":{"file_path":"docs/plan/master-plan.md"}}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-consistent"

# Robustness
run_exit "consistency: ignores empty stdin" \
    0 "$PLAN_CONSISTENCY" '' ""
run_exit "consistency: ignores malformed event JSON" \
    0 "$PLAN_CONSISTENCY" 'not json' ""

# Edit tool: compute final content from existing file on disk
mkdir -p "$FIX_ROOT/pc-edit-consistent/docs/plan/phase-01-foundation/tasks"
cp "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/phase.md" \
   "$FIX_ROOT/pc-edit-consistent/docs/plan/phase-01-foundation/phase.md"
cp "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/tasks/T-001.md" \
   "$FIX_ROOT/pc-edit-consistent/docs/plan/phase-01-foundation/tasks/T-001.md"
cp "$FIX_ROOT/pc-consistent/docs/plan/phase-01-foundation/tasks/T-002.md" \
   "$FIX_ROOT/pc-edit-consistent/docs/plan/phase-01-foundation/tasks/T-002.md"

EDIT_CONSISTENT=$(printf '{"tool_name":"Edit","tool_input":{"file_path":"%s/docs/plan/phase-01-foundation/phase.md","old_string":"- Status: done","new_string":"- Status: done"}}' "$FIX_ROOT/pc-edit-consistent")
run_exit "consistency: allows Edit on consistent phase" \
    0 "$PLAN_CONSISTENCY" "$EDIT_CONSISTENT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-edit-consistent"

# Missing phase folder — fail-open (phase may not exist yet)
MP_MISSING_PHASE='{"tool_name":"Write","tool_input":{"file_path":"docs/plan/master-plan.md","content":"# Master Plan\n\n## Phases\n\n| Phase | Folder | Status | Tasks | Notes |\n|---|---|---|---|---|\n| 01 — New | phase-01-new/ | not-started | 0/0 done | — |\n"}}'
run_exit "consistency: fail-open when phase folder missing" \
    0 "$PLAN_CONSISTENCY" "$MP_MISSING_PHASE" "CLAUDE_PROJECT_DIR=$FIX_ROOT/pc-consistent"

# --- ISSUE-236 / ISSUE-282 ---
# pc_task <root> <phase> <id> <status>   /   pc_json <file_path> <content-file>
pc_task() { mkdir -p "$1/docs/plan/$2/tasks"; printf '# %s\n\n- Status: %s\n' "$3" "$4" > "$1/docs/plan/$2/tasks/$3.md"; }
pc_json() { node -e 'const fs=require("fs");process.stdout.write(JSON.stringify({tool_name:"Write",tool_input:{file_path:process.argv[1],content:fs.readFileSync(process.argv[2],"utf8")}}))' "$1" "$2"; }
PC=$FIX_ROOT/pc-236
pc_task "$PC" phase-53-a T-213 not-started; pc_task "$PC" phase-53-a T-214 not-started
pc_task "$PC" phase-54-b T-240 done
printf '%s\n' '# 53' '' '## Tasks' '' '| Task | Track | Status |' '|---|---|---|' '| T-213 | be | not-started |' '| T-214 | be | not-started |' > "$PC/docs/plan/phase-53-a/phase.md"
printf '%s\n' '# 54' '' '## Tasks' '' '| Task | Track | Status |' '|---|---|---|' '| T-240 | be | done |' > "$PC/docs/plan/phase-54-b/phase.md"
mp() {  # $1 = phase-53 count, $2 = phase-54 notes
  printf '%s\n' '# Master Plan' '' '## Phases' '' '| Phase | Folder | Status | Tasks | Notes |' '|---|---|---|---|---|' \
    "| 53 | phase-53-a/ | not-started | $1 | — |" "| 54 | phase-54-b/ | done | 1/1 | $2 |"; }
mp 0/1 'old' > "$PC/docs/plan/master-plan.md"          # phase-53 row is STALE on disk (1 declared, 2 real)
mp 0/1 'note edited' > "$FIX_ROOT/pc-236-sibling.md"
mp 0/3 'old' > "$FIX_ROOT/pc-236-still-wrong.md"
mp 0/2 'old' > "$FIX_ROOT/pc-236-fixed.md"
run_exit "consistency: a stale UNTOUCHED sibling row no longer blocks the write (ISSUE-236)" \
    0 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/master-plan.md "$FIX_ROOT/pc-236-sibling.md")" "CLAUDE_PROJECT_DIR=$PC"
run_stderr_contains "consistency: the untouched drift is still reported, as a warning" \
    "$PLAN_CONSISTENCY" "$(pc_json docs/plan/master-plan.md "$FIX_ROOT/pc-236-sibling.md")" "pre-existing drift NOT introduced by this write" "CLAUDE_PROJECT_DIR=$PC"
run_exit "consistency: the row being written still blocks when wrong" \
    2 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/master-plan.md "$FIX_ROOT/pc-236-still-wrong.md")" "CLAUDE_PROJECT_DIR=$PC"
run_exit "consistency: fixing the stale row is allowed" \
    0 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/master-plan.md "$FIX_ROOT/pc-236-fixed.md")" "CLAUDE_PROJECT_DIR=$PC"

# A `## Tasks` table interrupted by a note: every fragment is counted; a
# differently-shaped table in the same section (coverage keyed by task id) is not.
PF=$FIX_ROOT/pc-fragments
for t in T-250 T-251 T-252; do pc_task "$PF" phase-54-frag "$t" not-started; done
printf '%s\n' '# 54' '' '## Tasks' '' '| Task | Track | Status |' '|---|---|---|' '| T-250 | be | not-started |' '' \
  'T-251 and T-252 — filed 2026-09-16 as remediation:' '' '| T-251 | be | not-started |' '| T-252 | be | not-started |' '' \
  'Coverage:' '' '| Task | Surfaces | Count |' '|---|---|---|' '| T-250 | a, b | 2 |' '| **Total** | | **2** |' > "$PF/docs/plan/phase-54-frag/phase.md"
printf '%s\n' '## Phases' '' '| Phase | Folder | Status | Tasks | Notes |' '|---|---|---|---|---|' '| 54 | phase-54-frag/ | not-started | 0/3 | — |' > "$FIX_ROOT/pc-frag-3.md"
printf '%s\n' '## Phases' '' '| Phase | Folder | Status | Tasks | Notes |' '|---|---|---|---|---|' '| 54 | phase-54-frag/ | not-started | 0/1 | — |' > "$FIX_ROOT/pc-frag-1.md"
run_exit "consistency: all table fragments counted (3/3 allowed)" \
    0 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/master-plan.md "$FIX_ROOT/pc-frag-3.md")" "CLAUDE_PROJECT_DIR=$PF"
run_exit "consistency: first-fragment count (0/1) is refused" \
    2 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/master-plan.md "$FIX_ROOT/pc-frag-1.md")" "CLAUDE_PROJECT_DIR=$PF"
run_stderr_contains "consistency: a fragmented table is named on a phase.md write" \
    "$PLAN_CONSISTENCY" "$(pc_json docs/plan/phase-54-frag/phase.md "$PF/docs/plan/phase-54-frag/phase.md")" "separate table fragments" "CLAUDE_PROJECT_DIR=$PF"

# ISSUE-282: the id sets of `## Tasks` and tasks/*.md must agree.
PO=$FIX_ROOT/pc-282
for t in T-231 T-232 T-233; do pc_task "$PO" phase-53-ids "$t" not-started; done
printf '%s\n' '# 53' '' '## Tasks' '' '| Task | Track | Status |' '|---|---|---|' '| T-231 | be | not-started |' '| T-232 | be | not-started |' > "$FIX_ROOT/pc-282-orphan.md"
printf '%s\n' '# 53' '' '## Tasks' '' '| Task | Track | Status |' '|---|---|---|' '| T-231 | be | not-started |' '| T-232 | be | not-started |' '| T-233 | be | not-started |' '| T-234 | be | not-started |' > "$FIX_ROOT/pc-282-phantom.md"
printf '%s\n' '# 53' '' '## Tasks' '' '| Task | Track | Status |' '|---|---|---|' '| T-231 | be | not-started |' '| T-232 | be | not-started |' '| T-233 | be | not-started |' > "$FIX_ROOT/pc-282-ok.md"
run_exit "consistency: a task file with no table row blocks (orphan, ISSUE-282)" \
    2 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/phase-53-ids/phase.md "$FIX_ROOT/pc-282-orphan.md")" "CLAUDE_PROJECT_DIR=$PO"
run_stderr_contains "consistency: the orphan is named" \
    "$PLAN_CONSISTENCY" "$(pc_json docs/plan/phase-53-ids/phase.md "$FIX_ROOT/pc-282-orphan.md")" "NO row in phase.md \`## Tasks\`: T-233" "CLAUDE_PROJECT_DIR=$PO"
run_exit "consistency: a table row with no task file blocks (phantom)" \
    2 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/phase-53-ids/phase.md "$FIX_ROOT/pc-282-phantom.md")" "CLAUDE_PROJECT_DIR=$PO"
run_exit "consistency: matching id sets pass" \
    0 "$PLAN_CONSISTENCY" "$(pc_json docs/plan/phase-53-ids/phase.md "$FIX_ROOT/pc-282-ok.md")" "CLAUDE_PROJECT_DIR=$PO"

# ---------------- session-init-summary.cjs ----------------
echo
echo "session-init-summary.cjs:"
mkdir -p "$FIX_ROOT/session-empty"
mkdir -p "$FIX_ROOT/session-rich/docs"

cat > "$FIX_ROOT/session-rich/docs/SRS.md" <<EOF
Status: Signed-off
Last-Updated: 2026-04-15
Signed-off-by: BA
EOF

cat > "$FIX_ROOT/session-rich/docs/open-issues.md" <<EOF
### ISSUE-001
- State: open
### ISSUE-002
- State: resolved
### ISSUE-003
- State: resolved
EOF

mkdir -p "$FIX_ROOT/session-rich/docs/plan"
cat > "$FIX_ROOT/session-rich/docs/plan/master-plan.md" <<EOF
# Master Plan

- SRS: docs/SRS.md (Status: Signed-off, Last-Updated: 2026-04-15)
- Project shape: 3 phases, 5 tasks total

## Phases

| Phase | Folder | Status | Tasks | Notes |
|---|---|---|---|---|
| 01 — Foundation | phase-01-foundation/ | done | 2/2 done | — |
| 02 — Auth | phase-02-auth/ | in-progress | 1/2 done, 1 in-progress | — |
| 03 — Profile | phase-03-profile/ | not-started | 0/1 done | — |

## Running tasks

| Task | Phase | Track | Status | Design sub-status |
|---|---|---|---|---|
| T-003 | 02 | be | in-progress | — |

## Phase-level changelog

| Date | Phase | Change |
|---|---|---|
| 2026-05-12 | 02 | started |
EOF

run_stdout_contains "shows SRS Signed-off"    "$SESSION_INIT" '{}' "SRS: Signed-off"          "CLAUDE_PROJECT_DIR=$FIX_ROOT/session-rich"
run_stdout_contains "shows open issues count" "$SESSION_INIT" '{}' "1 OPEN"                   "CLAUDE_PROJECT_DIR=$FIX_ROOT/session-rich"
run_stdout_contains "shows plan with 3 phases"     "$SESSION_INIT" '{}' "3 phase(s)"                  "CLAUDE_PROJECT_DIR=$FIX_ROOT/session-rich"
run_stdout_contains "shows phase done count"       "$SESSION_INIT" '{}' "1 done"                       "CLAUDE_PROJECT_DIR=$FIX_ROOT/session-rich"
run_stdout_contains "shows running task count"     "$SESSION_INIT" '{}' "1 running task(s)"            "CLAUDE_PROJECT_DIR=$FIX_ROOT/session-rich"
run_stdout_contains "handles missing files"   "$SESSION_INIT" '{}' "docs/SRS.md not found"    "CLAUDE_PROJECT_DIR=$FIX_ROOT/session-empty"
run_exit "always exits 0"                     0 "$SESSION_INIT" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/session-rich"

echo
echo "dispatch-journal-gc.cjs:"
GC_ROOT="$FIX_ROOT/dispatch-gc"
mkdir -p "$GC_ROOT/.claude/dispatch-journal" "$GC_ROOT/.worktrees"
printf 'baseline\n' > "$GC_ROOT/baseline.txt"
git -C "$GC_ROOT" init -b main >/dev/null 2>&1 || git -C "$GC_ROOT" init >/dev/null 2>&1
git -C "$GC_ROOT" checkout -B main >/dev/null 2>&1
git -C "$GC_ROOT" config user.name "Kit Test" >/dev/null
git -C "$GC_ROOT" config user.email "kit-test@example.com" >/dev/null
git -C "$GC_ROOT" add baseline.txt >/dev/null
git -C "$GC_ROOT" commit -m "test: baseline" >/dev/null
GC_HEAD="$(git -C "$GC_ROOT" rev-parse HEAD)"

cat > "$GC_ROOT/.claude/dispatch-journal/be-dev-T-001.json" <<EOF
{"task_id":"T-001","role":"be-dev","worktree":".worktrees/be-dev-T-001/","finalization":{"state":"finalized","main_commit":"$GC_HEAD"}}
EOF
run_stdout_contains "removes proven finalized journal" "$DISPATCH_GC" '{}' \
  "Garbage-collected 1 finalized dispatch journal entry" "CLAUDE_PROJECT_DIR=$GC_ROOT"
assert_path_state "proven finalized journal is gone" missing \
  "$GC_ROOT/.claude/dispatch-journal/be-dev-T-001.json"

cat > "$GC_ROOT/.claude/dispatch-journal/be-dev-T-005.json" <<EOF
{"task_id":"T-005","role":"be-dev","worktree":".worktrees/be-dev-T-005/","finalization":{"state":"finalized","main_commit":"$GC_HEAD"}}
EOF
run_stdout_contains "session summary invokes journal GC before scanning" "$SESSION_INIT" '{}' \
  "Garbage-collected 1 finalized dispatch journal entry" "CLAUDE_PROJECT_DIR=$GC_ROOT"
assert_path_state "session summary removes proven journal" missing \
  "$GC_ROOT/.claude/dispatch-journal/be-dev-T-005.json"

cat > "$GC_ROOT/.claude/dispatch-journal/be-dev-T-002.json" <<EOF
{"task_id":"T-002","role":"be-dev","worktree":".worktrees/be-dev-T-002/","finalization":{"state":"dispatched","main_commit":null}}
EOF
run_stdout_silent "leaves interrupted journal untouched" "$DISPATCH_GC" '{}' \
  "CLAUDE_PROJECT_DIR=$GC_ROOT"
assert_path_state "interrupted journal survives" present \
  "$GC_ROOT/.claude/dispatch-journal/be-dev-T-002.json"

cat > "$GC_ROOT/.claude/dispatch-journal/be-dev-T-003.json" <<EOF
{"task_id":"T-003","role":"be-dev","worktree":".worktrees/be-dev-T-003/","finalization":{"state":"finalized","main_commit":"0000000000000000000000000000000000000000"}}
EOF
run_stdout_silent "leaves unprovable finalized journal untouched" "$DISPATCH_GC" '{}' \
  "CLAUDE_PROJECT_DIR=$GC_ROOT"
assert_path_state "unprovable finalized journal survives" present \
  "$GC_ROOT/.claude/dispatch-journal/be-dev-T-003.json"

mkdir -p "$GC_ROOT/.worktrees/be-dev-T-004"
cat > "$GC_ROOT/.claude/dispatch-journal/be-dev-T-004.json" <<EOF
{"task_id":"T-004","role":"be-dev","worktree":".worktrees/be-dev-T-004/","finalization":{"state":"finalized","main_commit":"$GC_HEAD"}}
EOF
run_stdout_silent "leaves finalized journal while worktree remains" "$DISPATCH_GC" '{}' \
  "CLAUDE_PROJECT_DIR=$GC_ROOT"
assert_path_state "journal with remaining worktree survives" present \
  "$GC_ROOT/.claude/dispatch-journal/be-dev-T-004.json"

if command -v git >/dev/null 2>&1; then
  GIT_FIX="$FIX_ROOT/session-head-ahead"
  mkdir -p "$GIT_FIX/docs"
  cat > "$GIT_FIX/docs/SRS.md" <<EOF
Status: Signed-off
EOF
  git -C "$GIT_FIX" init -b main >/dev/null 2>&1 || git -C "$GIT_FIX" init >/dev/null 2>&1
  git -C "$GIT_FIX" checkout -B main >/dev/null 2>&1
  git -C "$GIT_FIX" config user.name "Kit Test" >/dev/null
  git -C "$GIT_FIX" config user.email "kit-test@example.com" >/dev/null
  git -C "$GIT_FIX" add docs/SRS.md >/dev/null
  git -C "$GIT_FIX" commit -m "test: initial" >/dev/null
  git -C "$GIT_FIX" checkout -b qa/report >/dev/null 2>&1
  printf '\nUpdate\n' >> "$GIT_FIX/docs/SRS.md"
  git -C "$GIT_FIX" add docs/SRS.md >/dev/null
  git -C "$GIT_FIX" commit -m "test: qa report" >/dev/null
  run_stdout_contains "warns when HEAD is ahead of main ref" \
      "$SESSION_INIT" '{}' "HEAD is ahead of main by 1 commit(s)" "CLAUDE_PROJECT_DIR=$GIT_FIX"
fi

# ---------------- kit-role-dispatch-guard.cjs ----------------
echo
echo "kit-role-dispatch-guard.cjs:"
# Allows non-Task tool calls untouched
run_exit "ignores non-Task tool (Read)"                  0 "$ROLE_GUARD" '{"tool_name":"Read","tool_input":{"file_path":"docs/SRS.md"}}'
run_exit "ignores Task with specialized subagent_type"   0 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"ba","prompt":"Run BA Mode F on docs/requirements/"}}'
run_exit "ignores Task with sa subagent_type"            0 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"sa","prompt":"Run SA extract mode against the archaeology report"}}'
run_exit "allows general-purpose for non-kit-role work"  0 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose","prompt":"Summarize the recent commits"}}'

# BLOCK: general-purpose dispatch with kit-role signals in the prompt
run_exit "blocks general-purpose with BA Mode F prompt"   2 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose","prompt":"Run BA Mode F to synthesize SRS from docs/requirements/"}}'
run_exit "blocks general-purpose with SA extract prompt"  2 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose","prompt":"Run SA extract mode against the codebase archaeology report"}}'
run_exit "blocks general-purpose with QA-Author prompt"   2 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose","prompt":"Run QA-Author by-us mode for US-001"}}'
run_exit "blocks general-purpose with kit artifact path"  2 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose","prompt":"Update docs/user-stories/US-005 with new Business Rules"}}'
run_exit "blocks general-purpose with archaeologist sig"  2 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose","prompt":"Run Codebase Archaeologist on services/webshop"}}'

# Escape hatch: CLAUDE_ALLOW_GENERAL_PURPOSE=1
run_exit "escape hatch CLAUDE_ALLOW_GENERAL_PURPOSE=1"    0 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose","prompt":"Run BA Mode F to synthesize SRS"}}' "CLAUDE_ALLOW_GENERAL_PURPOSE=1"

# Robustness
run_exit "ignores empty stdin"                            0 "$ROLE_GUARD" ''
run_exit "ignores malformed event JSON"                   0 "$ROLE_GUARD" 'not json'
run_exit "ignores Task with no prompt"                    0 "$ROLE_GUARD" '{"tool_name":"Task","tool_input":{"subagent_type":"general-purpose"}}'

# ---------------- acceptance-scenarios-validator.cjs ----------------
echo
echo "acceptance-scenarios-validator.cjs:"
# Build US/FR content fixtures (escaped for JSON)
US_GOOD='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-001.md","content":"# US-001\n\n## Acceptance Scenarios\n\n### Scenario 1: Happy path\n- **Given** state X\n- **When** action Y\n- **Then** outcome Z\n"}}'
US_NO_SECTION='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-002.md","content":"# US-002\n\n## Description\nNo Acceptance Scenarios section.\n"}}'
US_SECTION_NO_GWT='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-003.md","content":"# US-003\n\n## Acceptance Scenarios\n\n### Scenario 1: empty\nNo Given/When/Then here.\n"}}'
US_PARTIAL_GWT='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-004.md","content":"# US-004\n\n## Acceptance Scenarios\n\n### Scenario 1: half done\n- **Given** state X\n- **When** action Y\n(no Then)\n"}}'
FR_GOOD='{"tool_name":"Write","tool_input":{"file_path":"docs/frs/FR-001.md","content":"# FR-001\n\n## Acceptance Scenarios\n\n### Scenario 1: success\n- **Given** preconditions\n- **When** request\n- **Then** 200 response\n"}}'
FR_NO_SECTION='{"tool_name":"Write","tool_input":{"file_path":"docs/frs/FR-002.md","content":"# FR-002\n\n## Description\nNo Acceptance Scenarios.\n"}}'

run_exit "allows US with valid G/W/T triple"           0 "$SCENARIOS_VALIDATOR" "$US_GOOD"
run_exit "blocks US without Acceptance Scenarios"      2 "$SCENARIOS_VALIDATOR" "$US_NO_SECTION"
run_exit "blocks US with section but no G/W/T"         2 "$SCENARIOS_VALIDATOR" "$US_SECTION_NO_GWT"
run_exit "blocks US with partial G/W/T (no Then)"      2 "$SCENARIOS_VALIDATOR" "$US_PARTIAL_GWT"
run_exit "allows FR with valid G/W/T triple"           0 "$SCENARIOS_VALIDATOR" "$FR_GOOD"
run_exit "blocks FR without Acceptance Scenarios"      2 "$SCENARIOS_VALIDATOR" "$FR_NO_SECTION"

# Non-US/FR paths pass through
run_exit "ignores SRS.md"                              0 "$SCENARIOS_VALIDATOR" '{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"# SRS\nNo Acceptance Scenarios.\n"}}'
run_exit "ignores non-Write tool"                      0 "$SCENARIOS_VALIDATOR" '{"tool_name":"Read","tool_input":{"file_path":"docs/user-stories/US-001.md"}}'
run_exit "ignores empty stdin"                         0 "$SCENARIOS_VALIDATOR" ''
run_exit "ignores malformed event JSON"                0 "$SCENARIOS_VALIDATOR" 'not json'

# Fenced code blocks inside the file body don't fake out the parser
US_FENCED='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-005.md","content":"# US-005\n\n## Description\n\n\u0060\u0060\u0060\n## Acceptance Scenarios\n- **Given** fake\n- **When** fake\n- **Then** fake\n\u0060\u0060\u0060\n"}}'
run_exit "blocks US with fenced-only Acceptance Scenarios"  2 "$SCENARIOS_VALIDATOR" "$US_FENCED"

# ---------------- self-containment-validator.cjs ----------------
echo
echo "self-containment-validator.cjs:"

# Build content fixtures
# Self-contained US (only audit annotations + lateral refs)
US_OK='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-001.md","content":"# US-001\n\n- **Synthesized-From:** docs/requirements/spec.md\n- **Linked FRs:** FR-001\n\n## Pre-conditions\n\nUser is authenticated.\n"}}'
# US with body-content back-reference to docs/requirements/
US_BAD_REQ='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-002.md","content":"# US-002\n\n## Pre-conditions\n\nSee docs/requirements/api-spec.md for the full schema.\n"}}'
# US with archaeology-report back-reference
US_BAD_ARCH='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-003.md","content":"# US-003\n\n## Business Rules\n\nDetails in docs/archaeology-reports/webshop.md for the full rule.\n"}}'
# SRS with body-content Confluence reference
SRS_BAD_EXT='{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"# SRS\n\n## Security\n\nSee Confluence page X for the security policy.\n"}}'
# Architecture.md with code-path reference
ARCH_BAD_CODE='{"tool_name":"Write","tool_input":{"file_path":"docs/architecture.md","content":"# Architecture\n\n## Components\n\nSee services/cart/handler.ts for the implementation.\n"}}'
# FR file with audit annotation only (allowed)
FR_OK='{"tool_name":"Write","tool_input":{"file_path":"docs/frs/FR-001.md","content":"# FR-001\n\n- **Source:** confluence://wiki.example.com/spaces/PROD/pages/12345\n- **Linked Component:** Join Handler\n\n## Description\n\nThe handler processes incoming join requests.\n"}}'

run_exit "allows US with only audit annotations"        0 "$SELF_CONTAINMENT" "$US_OK"
run_exit "blocks US body refs to docs/requirements/"    2 "$SELF_CONTAINMENT" "$US_BAD_REQ"
run_exit "blocks US body refs to docs/archaeology-reports/" 2 "$SELF_CONTAINMENT" "$US_BAD_ARCH"
run_exit "blocks SRS body refs to Confluence"           2 "$SELF_CONTAINMENT" "$SRS_BAD_EXT"
run_exit "blocks architecture.md refs to code paths"    2 "$SELF_CONTAINMENT" "$ARCH_BAD_CODE"
run_exit "allows FR with audit annotation only"         0 "$SELF_CONTAINMENT" "$FR_OK"

# Changelog mentions of upstream paths are allowed
SRS_CHANGELOG_OK='{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"# SRS\n\n## 10. Changelog\n\n| Date | Change |\n| 2026-05-20 | BA Mode F ingested 6 fragments from docs/requirements/ | BA |\n"}}'
run_exit "allows changelog mentions of upstream paths"  0 "$SELF_CONTAINMENT" "$SRS_CHANGELOG_OK"

# Fenced code blocks containing back-references are allowed (illustrative)
US_FENCED_REF='{"tool_name":"Write","tool_input":{"file_path":"docs/user-stories/US-004.md","content":"# US-004\n\n## Description\n\nSee example below.\n\n\u0060\u0060\u0060\nsee docs/requirements/example.md\n\u0060\u0060\u0060\n"}}'
run_exit "allows back-refs inside fenced code blocks"   0 "$SELF_CONTAINMENT" "$US_FENCED_REF"

# Non-kit-artifact paths pass through
run_exit "ignores non-kit-artifact paths"               0 "$SELF_CONTAINMENT" '{"tool_name":"Write","tool_input":{"file_path":"docs/open-issues.md","content":"See docs/requirements/notes.md for details."}}'
run_exit "ignores non-Write tool"                       0 "$SELF_CONTAINMENT" '{"tool_name":"Read","tool_input":{"file_path":"docs/SRS.md"}}'
run_exit "ignores empty stdin"                          0 "$SELF_CONTAINMENT" ''
run_exit "ignores malformed event JSON"                 0 "$SELF_CONTAINMENT" 'not json'

# Test case + UI handoff coverage
TC_BAD='{"tool_name":"Write","tool_input":{"file_path":"docs/test-cases/by-us/US-001/functional.md","content":"# TCs\n\nDetails in docs/requirements/test-plan.md\n"}}'
HANDOFF_BAD='{"tool_name":"Write","tool_input":{"file_path":"docs/uiux/handoffs/T-001.md","content":"# Handoff\n\nSee Confluence page for color palette.\n"}}'
run_exit "blocks test-case body refs to upstream"       2 "$SELF_CONTAINMENT" "$TC_BAD"
run_exit "blocks UI handoff body refs to upstream"      2 "$SELF_CONTAINMENT" "$HANDOFF_BAD"

# ---------------- external-integration-adequacy-validator.cjs ----------------
echo
echo "external-integration-adequacy-validator.cjs:"

# Set up fixture filesystems for hook to scan
mkdir -p "$FIX_ROOT/ext-allow/docs/external-integrations"
cat > "$FIX_ROOT/ext-allow/docs/external-integrations/passport.md" <<'EOF'
# External Integration — Account/Passport
- **Adequacy:** adequate
EOF
cat > "$FIX_ROOT/ext-allow/docs/external-integrations/kafka.md" <<'EOF'
# External Integration — Kafka
- **Adequacy:** adequate
EOF

mkdir -p "$FIX_ROOT/ext-bad-inadequate/docs/external-integrations"
cat > "$FIX_ROOT/ext-bad-inadequate/docs/external-integrations/passport.md" <<'EOF'
# External Integration — Account/Passport
- **Adequacy:** adequate
EOF
cat > "$FIX_ROOT/ext-bad-inadequate/docs/external-integrations/stripe.md" <<'EOF'
# External Integration — Stripe
- **Adequacy:** inadequate
EOF

mkdir -p "$FIX_ROOT/ext-bad-deferred/docs/external-integrations"
cat > "$FIX_ROOT/ext-bad-deferred/docs/external-integrations/analytics.md" <<'EOF'
# External Integration — Analytics
- **Adequacy:** deferred
EOF

mkdir -p "$FIX_ROOT/ext-bad-missing/docs/external-integrations"
cat > "$FIX_ROOT/ext-bad-missing/docs/external-integrations/kafka.md" <<'EOF'
# External Integration — Kafka
- **Owner team:** Platform Eng
EOF

mkdir -p "$FIX_ROOT/ext-empty/docs"
# No docs/external-integrations/ folder at all (self-contained product)

# Payloads — Write a SRS with Status: Signed-off (note: backslash-n is LITERAL in JSON)
SRS_SIGNED='{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"# SRS\n\nStatus: Signed-off\nLast-Updated: 2026-05-21\nSigned-off-by: BA\n"}}'
SRS_DRAFT='{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"# SRS\n\nStatus: Draft\nLast-Updated: 2026-05-21\n"}}'
SRS_IN_REVIEW='{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"# SRS\n\nStatus: In-Review\nLast-Updated: 2026-05-21\n"}}'

# Allow cases
run_exit "allows Signed-off when all integrations are adequate" 0 "$EXT_ADEQUACY" "$SRS_SIGNED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-allow"
run_exit "allows Signed-off when no integrations folder exists" 0 "$EXT_ADEQUACY" "$SRS_SIGNED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-empty"
run_exit "allows Status: Draft (gate fires only on Signed-off)" 0 "$EXT_ADEQUACY" "$SRS_DRAFT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-bad-inadequate"
run_exit "allows Status: In-Review (gate fires only on Signed-off)" 0 "$EXT_ADEQUACY" "$SRS_IN_REVIEW" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-bad-inadequate"

# Block cases
run_exit "blocks Signed-off when one integration is inadequate" 2 "$EXT_ADEQUACY" "$SRS_SIGNED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-bad-inadequate"
run_exit "blocks Signed-off when one integration is deferred (strict gate)" 2 "$EXT_ADEQUACY" "$SRS_SIGNED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-bad-deferred"
run_exit "blocks Signed-off when an integration is missing Adequacy field" 2 "$EXT_ADEQUACY" "$SRS_SIGNED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-bad-missing"

# Edit-tool fixture — existing SRS on disk, edit flips Status to Signed-off
mkdir -p "$FIX_ROOT/ext-edit-allow/docs/external-integrations"
cat > "$FIX_ROOT/ext-edit-allow/docs/external-integrations/passport.md" <<'EOF'
# External Integration — Account/Passport
- **Adequacy:** adequate
EOF
cat > "$FIX_ROOT/ext-edit-allow/docs/SRS.md" <<'EOF'
# SRS

Status: In-Review
Last-Updated: 2026-05-20
EOF
mkdir -p "$FIX_ROOT/ext-edit-block/docs/external-integrations"
cat > "$FIX_ROOT/ext-edit-block/docs/external-integrations/stripe.md" <<'EOF'
# External Integration — Stripe
- **Adequacy:** inadequate
EOF
cat > "$FIX_ROOT/ext-edit-block/docs/SRS.md" <<'EOF'
# SRS

Status: In-Review
Last-Updated: 2026-05-20
EOF

# Use ABSOLUTE file_path for Edit (hook needs to read actual file)
SRS_EDIT_ALLOW=$(printf '{"tool_name":"Edit","tool_input":{"file_path":"%s/docs/SRS.md","old_string":"Status: In-Review","new_string":"Status: Signed-off"}}' "$FIX_ROOT/ext-edit-allow")
SRS_EDIT_BLOCK=$(printf '{"tool_name":"Edit","tool_input":{"file_path":"%s/docs/SRS.md","old_string":"Status: In-Review","new_string":"Status: Signed-off"}}' "$FIX_ROOT/ext-edit-block")
run_exit "allows Edit flipping to Signed-off when all adequate" 0 "$EXT_ADEQUACY" "$SRS_EDIT_ALLOW" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-edit-allow"
run_exit "blocks Edit flipping to Signed-off when inadequate" 2 "$EXT_ADEQUACY" "$SRS_EDIT_BLOCK" "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-edit-block"

# Non-trigger cases
run_exit "ignores non-SRS file_path (other docs)"             0 "$EXT_ADEQUACY" '{"tool_name":"Write","tool_input":{"file_path":"docs/open-issues.md","content":"Status: Signed-off"}}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/ext-bad-inadequate"
run_exit "ignores non-Write/Edit tool"                        0 "$EXT_ADEQUACY" '{"tool_name":"Read","tool_input":{"file_path":"docs/SRS.md"}}'
run_exit "ignores empty stdin (ext-adequacy)"                 0 "$EXT_ADEQUACY" ''
run_exit "ignores malformed event JSON (ext-adequacy)"        0 "$EXT_ADEQUACY" 'not json'

# ---------------- environment-config-validator.cjs ----------------
echo
echo "environment-config-validator.cjs:"

env_srs_payload_from_file() {
  local file="$1"
  python3 - "$file" <<'PY'
import json, sys
content = open(sys.argv[1], encoding='utf-8').read()
print(json.dumps({
  'tool_name': 'Write',
  'tool_input': {'file_path': 'docs/SRS.md', 'content': content}
}))
PY
}

mkdir -p "$FIX_ROOT/env-config"
cat > "$FIX_ROOT/env-config/valid-fe-be.md" <<'EOF'
# SRS

**Status:** Ready-for-Sign-off
**Frontend-Framework:** ReactJS
**Backend-Track:** backend-web
**Backend-Framework:** TypeScript with Express

#### 3.4.6 Environment Configuration

| Environment | Endpoint/source profile | Owner |
|---|---|---|
| local | `.env.local` and local compose network | Dev |
| testing/staging | staging secret store and staging URLs | DevOps |
| production | production secret store and production URLs | DevOps |

| Env Var | Owner | Required environments | Purpose | Secret? | Config source |
|---|---|---|---|---|---|
| BACKEND_API_ENDPOINT | frontend | all | Backend API base URL consumed by the frontend | no | frontend/.env.example |
| DATABASE_URL | backend | all | Database connection URL for the API | yes | backend/.env.example |
EOF

cat > "$FIX_ROOT/env-config/missing-section.md" <<'EOF'
# SRS

Status: Ready-for-Sign-off
Frontend-Framework: ReactJS
Backend-Track: backend-web
Backend-Framework: TypeScript with Express
EOF

cat > "$FIX_ROOT/env-config/missing-staging.md" <<'EOF'
# SRS

Status: Ready-for-Sign-off
Frontend-Framework: ReactJS
Backend-Track: backend-web
Backend-Framework: TypeScript with Express

#### 3.4.6 Environment Configuration

| Environment | Endpoint/source profile | Owner |
|---|---|---|
| local | `.env.local` and local compose network | Dev |
| production | production secret store and production URLs | DevOps |

| Env Var | Owner | Required environments | Purpose | Secret? | Config source |
|---|---|---|---|---|---|
| BACKEND_API_ENDPOINT | frontend | all | Backend API base URL consumed by the frontend | no | frontend/.env.example |
EOF

cat > "$FIX_ROOT/env-config/no-fe-api-endpoint.md" <<'EOF'
# SRS

Status: Ready-for-Sign-off
Frontend-Framework: ReactJS
Backend-Track: backend-web
Backend-Framework: TypeScript with Express

#### 3.4.6 Environment Configuration

| Environment | Endpoint/source profile | Owner |
|---|---|---|
| local | `.env.local` and local compose network | Dev |
| testing/staging | staging secret store and staging URLs | DevOps |
| production | production secret store and production URLs | DevOps |

| Env Var | Owner | Required environments | Purpose | Secret? | Config source |
|---|---|---|---|---|---|
| PUBLIC_SITE_URL | frontend | all | Public site canonical URL | no | frontend/.env.example |
| DATABASE_URL | backend | all | Database connection URL for the API | yes | backend/.env.example |
EOF

cat > "$FIX_ROOT/env-config/backend-only.md" <<'EOF'
# SRS

Status: Signed-off
Frontend-Framework: N/A
Backend-Track: backend-service
Backend-Framework: Python with FastAPI

#### 3.4.6 Environment Configuration

| Environment | Endpoint/source profile | Owner |
|---|---|---|
| local | `.env.local` and local compose network | Dev |
| testing/staging | staging secret store | DevOps |
| production | production secret store | DevOps |

| Env Var | Owner | Required environments | Purpose | Secret? | Config source |
|---|---|---|---|---|---|
| DATABASE_URL | backend | all | Database connection URL for the worker | yes | backend/.env.example |
EOF

cat > "$FIX_ROOT/env-config/no-runtime.md" <<'EOF'
# SRS

Status: Signed-off
Frontend-Framework: N/A
Backend-Track: N/A
Backend-Framework: N/A
EOF

cat > "$FIX_ROOT/env-config/in-review.md" <<'EOF'
# SRS

Status: In-Review
Frontend-Framework: ReactJS
Backend-Track: backend-web
Backend-Framework: TypeScript with Express
EOF

run_exit "env-config: allows FE+BE signoff with three tiers and endpoint var" 0 \
    "$ENV_CONFIG" "$(env_srs_payload_from_file "$FIX_ROOT/env-config/valid-fe-be.md")"
run_exit "env-config: blocks FE+BE signoff when section missing" 2 \
    "$ENV_CONFIG" "$(env_srs_payload_from_file "$FIX_ROOT/env-config/missing-section.md")"
run_exit "env-config: blocks when testing/staging tier missing" 2 \
    "$ENV_CONFIG" "$(env_srs_payload_from_file "$FIX_ROOT/env-config/missing-staging.md")"
run_exit "env-config: blocks FE+BE without frontend backend/API endpoint var" 2 \
    "$ENV_CONFIG" "$(env_srs_payload_from_file "$FIX_ROOT/env-config/no-fe-api-endpoint.md")"
run_exit "env-config: allows backend-only signoff with backend runtime vars" 0 \
    "$ENV_CONFIG" "$(env_srs_payload_from_file "$FIX_ROOT/env-config/backend-only.md")"
run_exit "env-config: skips no-runtime SRS" 0 \
    "$ENV_CONFIG" "$(env_srs_payload_from_file "$FIX_ROOT/env-config/no-runtime.md")"
run_exit "env-config: skips In-Review SRS" 0 \
    "$ENV_CONFIG" "$(env_srs_payload_from_file "$FIX_ROOT/env-config/in-review.md")"

mkdir -p "$FIX_ROOT/env-edit/docs"
cp "$FIX_ROOT/env-config/missing-section.md" "$FIX_ROOT/env-edit/docs/SRS.md"
ENV_EDIT_BLOCK=$(printf '{"tool_name":"Edit","tool_input":{"file_path":"%s/docs/SRS.md","old_string":"Status: Ready-for-Sign-off","new_string":"Status: Signed-off"}}' "$FIX_ROOT/env-edit")
run_exit "env-config: blocks Edit to Signed-off when env section missing" 2 \
    "$ENV_CONFIG" "$ENV_EDIT_BLOCK" "CLAUDE_PROJECT_DIR=$FIX_ROOT/env-edit"

# ---------------- qa-runtime-evidence-validator.cjs ----------------
echo
echo "qa-runtime-evidence-validator.cjs:"

# --- Fixtures ---

# be task file (track: be) — hook should gate this
mkdir -p "$FIX_ROOT/qa-be/docs/plan/phase-01-worker/tasks"
cat > "$FIX_ROOT/qa-be/docs/plan/phase-01-worker/tasks/T-052.md" <<'EOF'
# T-052 — Worker pipeline smoke

- Phase: phase-01-worker/
- Track: be
- Status: in-test
- DoD: Pipeline runs end-to-end
EOF

# fe task file (track: fe) — hook should skip (only gates be/be+fe)
mkdir -p "$FIX_ROOT/qa-fe/docs/plan/phase-02-ui/tasks"
cat > "$FIX_ROOT/qa-fe/docs/plan/phase-02-ui/tasks/T-060.md" <<'EOF'
# T-060 — UI dashboard

- Phase: phase-02-ui/
- Track: fe
- Status: in-test
- DoD: Dashboard renders
EOF

# be+fe task file
mkdir -p "$FIX_ROOT/qa-befe/docs/plan/phase-03-api-ui/tasks"
cat > "$FIX_ROOT/qa-befe/docs/plan/phase-03-api-ui/tasks/T-070.md" <<'EOF'
# T-070 — API + UI combined

- Phase: phase-03-api-ui/
- Track: be+fe
- Status: in-test
- DoD: API serves, UI displays
EOF

# Task file with **Track:** (bold variant)
mkdir -p "$FIX_ROOT/qa-be-bold/docs/plan/phase-01-worker/tasks"
cat > "$FIX_ROOT/qa-be-bold/docs/plan/phase-01-worker/tasks/T-052.md" <<'EOF'
# T-052 — Worker pipeline smoke

- Phase: phase-01-worker/
- **Track:** be
- Status: in-test
- DoD: Pipeline runs end-to-end
EOF

# --- QA report payloads ---

# BE task: QA report with runtime evidence (smoke test PASS)
QA_RUNTIME_GOOD='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-052.md","content":"# QA Report T-052\n\n| FR-001 | Repository Sync | smoke test PASS, curl /api/sync returned 200 | PASS |\n| FR-002 | Worker Trigger | curl /api/trigger executed successfully | PASS |\n"}}'

# BE task: QA report with only "Code: ..., unit tests pass" (Bug 4 pattern)
QA_CODE_EXISTS_ONLY='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-052.md","content":"# QA Report T-052\n\n| FR-001 | Repository Sync | Code: server/src/sync.ts, unit tests pass | PASS |\n| FR-002 | Worker Trigger | Code: server/src/trigger.ts, implementation exists | PASS |\n"}}'

# BE task: QA report with Smoke section + PASS (blanket coverage even if FR rows are thin)
QA_SMOKE_SECTION='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-052.md","content":"# QA Report T-052\n\n| FR-001 | Repository Sync | Code: server/src/sync.ts, unit tests pass | PASS |\n\n## Smoke test results\n\nExecuted smoke test suite against local deployment. All endpoints responded correctly.\n\n- curl /api/sync → 200 OK (verified)\n- curl /api/trigger → 202 Accepted (verified)\n\nSmoke PASS.\n"}}'

# FE task: QA report with code-exists-only (should be SKIPPED — only gates be/be+fe)
QA_FE_CODE_EXISTS='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-060.md","content":"# QA Report T-060\n\n| FR-010 | Dashboard | Code: src/Dashboard.tsx, unit tests pass | PASS |\n"}}'

# be+fe task: QA report with runtime evidence
QA_BEFE_RUNTIME='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-070.md","content":"# QA Report T-070\n\n| FR-020 | API + UI | curl /api/data returned 200, Playwright e2e PASS | PASS |\n"}}'

# be+fe task: QA report with code-exists-only
QA_BEFE_CODE_EXISTS='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-070.md","content":"# QA Report T-070\n\n| FR-020 | API + UI | Code: src/api.ts, unit tests pass | PASS |\n"}}'

# Unknown task ID (no task file found — fail-open)
QA_UNKNOWN_TASK='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-999.md","content":"# QA Report T-999\n\n| FR-001 | Something | Code: src/x.ts, unit tests pass | PASS |\n"}}'

# Non-QA-report write (should pass through)
QA_NON_REPORT='{"tool_name":"Write","tool_input":{"file_path":"docs/deploy-reports/T-052.md","content":"Deployed successfully."}}'

# Read tool (should pass through)
QA_READ='{"tool_name":"Read","tool_input":{"file_path":"docs/qa-reports/T-052.md"}}'

# BE task with mixed evidence: some FR rows have runtime, some don't (should PASS — at least one has runtime)
QA_MIXED='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-052.md","content":"# QA Report T-052\n\n| FR-001 | Repository Sync | Code: server/src/sync.ts, unit tests pass | PASS |\n| FR-002 | Worker Trigger | curl /api/trigger returned 202 | PASS |\n"}}'

# Integration test section with PASS results
QA_INTEGRATION_SECTION='{"tool_name":"Write","tool_input":{"file_path":"docs/qa-reports/T-052.md","content":"# QA Report T-052\n\n| FR-001 | Repository Sync | Code: server/src/sync.ts, unit tests pass | PASS |\n\n## Integration test execution\n\nIntegration test suite ran against staging. All API contracts verified.\n\nIntegration test PASS.\n"}}'

# --- Tests ---

# Core Bug 4 fix: BE task QA report must have runtime evidence
run_exit "qa-evidence: allows be task report with runtime evidence" \
    0 "$QA_EVIDENCE" "$QA_RUNTIME_GOOD" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"
run_exit "qa-evidence: blocks be task report with code-exists-only" \
    2 "$QA_EVIDENCE" "$QA_CODE_EXISTS_ONLY" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"
run_exit "qa-evidence: allows be task report with Smoke section + PASS" \
    0 "$QA_EVIDENCE" "$QA_SMOKE_SECTION" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"
run_exit "qa-evidence: allows be task report with mixed evidence (some runtime)" \
    0 "$QA_EVIDENCE" "$QA_MIXED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"
run_exit "qa-evidence: allows be task report with Integration section + PASS" \
    0 "$QA_EVIDENCE" "$QA_INTEGRATION_SECTION" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"

# FE task — hook skips (only gates be/be+fe)
run_exit "qa-evidence: skips fe task report with code-exists-only" \
    0 "$QA_EVIDENCE" "$QA_FE_CODE_EXISTS" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-fe"

# be+fe task — hook gates this too
run_exit "qa-evidence: allows be+fe task report with runtime evidence" \
    0 "$QA_EVIDENCE" "$QA_BEFE_RUNTIME" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-befe"
run_exit "qa-evidence: blocks be+fe task report with code-exists-only" \
    2 "$QA_EVIDENCE" "$QA_BEFE_CODE_EXISTS" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-befe"

# Fail-open cases
run_exit "qa-evidence: fail-open when task file not found" \
    0 "$QA_EVIDENCE" "$QA_UNKNOWN_TASK" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"
run_exit "qa-evidence: ignores non-QA-report writes" \
    0 "$QA_EVIDENCE" "$QA_NON_REPORT" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"
run_exit "qa-evidence: ignores Read tool" \
    0 "$QA_EVIDENCE" "$QA_READ" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"

# Bold **Track:** variant
run_exit "qa-evidence: handles bold **Track:** be variant" \
    2 "$QA_EVIDENCE" "$QA_CODE_EXISTS_ONLY" "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be-bold"

# Robustness
run_exit "qa-evidence: ignores empty stdin" \
    0 "$QA_EVIDENCE" '' "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"
run_exit "qa-evidence: ignores malformed event JSON" \
    0 "$QA_EVIDENCE" 'not json' "CLAUDE_PROJECT_DIR=$FIX_ROOT/qa-be"

# ---------------- messy fixtures (fence-stripping regression tests) ----------------
# Each kit-format markdown file may contain a fenced "for reference, here's the format"
# block at the top, copied from CLAUDE.md or the ingestion checklist. Hooks must ignore
# such fenced content and parse only real entries.
echo
echo "messy fixtures (fence-stripping regression):"

# SRS with fenced header reference + real header
mkdir -p "$FIX_ROOT/messy-srs/docs"
cat > "$FIX_ROOT/messy-srs/docs/SRS.md" <<'EOF'
# SRS

Format reference — every SRS has this header. The values shown are placeholders:

```
Status: Draft | In-Review | Signed-off
Last-Updated: <ISO-8601>
Signed-off-by: BA
Designated Design Approver: <name | TBD>
```

Status: Signed-off
Last-Updated: 2026-05-10
Signed-off-by: BA
Designated Design Approver: Viet Phan

# US-001 — example user story
EOF

run_stdout_silent "srs-status-guard ignores fenced example, sees real Signed-off" \
    "$SRS_GUARD" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/messy-srs"
run_stdout_contains "session-init reports real SRS: Signed-off" \
    "$SESSION_INIT" '{}' "SRS: Signed-off" "CLAUDE_PROJECT_DIR=$FIX_ROOT/messy-srs"

# open-issues.md with fenced template + real entries (one open, one resolved)
mkdir -p "$FIX_ROOT/messy-oi/docs"
cat > "$FIX_ROOT/messy-oi/docs/open-issues.md" <<'EOF'
# Open Issues

Format reference — copy this when adding a new entry:

```
### ISSUE-EXAMPLE — Template only
- Date: <ISO-8601>
- Raised by: <agent>
- Track: be | fe | be+fe | infra | qa | cross-cutting
- Severity: low | medium | high
- State: open
```

### ISSUE-001 — Real open issue
- Date: 2026-05-10T08:00:00Z
- Raised by: ba
- State: open

### ISSUE-002 — Real resolved issue
- Date: 2026-05-09T10:00:00Z
- State: resolved
EOF

run_stdout_contains "oi-gate ignores fenced ISSUE-EXAMPLE, only reports ISSUE-001" \
    "$OI_GATE" '{}' "1 open issue(s)" "CLAUDE_PROJECT_DIR=$FIX_ROOT/messy-oi"
run_stdout_contains "oi-gate lists only ISSUE-001 not ISSUE-EXAMPLE" \
    "$OI_GATE" '{}' "ISSUE-001" "CLAUDE_PROJECT_DIR=$FIX_ROOT/messy-oi"
# Assert the example ID does NOT appear in stdout
unset CLAUDE_PRIVACY_OK CLAUDE_ORCHESTRATOR CLAUDE_PROJECT_DIR
printf '{}' | CLAUDE_PROJECT_DIR="$FIX_ROOT/messy-oi" node "$OI_GATE" >"$STDOUT_TMP" 2>"$STDERR_TMP"
if grep -qF "ISSUE-EXAMPLE" "$STDOUT_TMP"; then
  printf "  FAIL  oi-gate must NOT include fenced ISSUE-EXAMPLE in output\n"
  sed 's/^/        stdout: /' "$STDOUT_TMP"
  FAIL=$((FAIL+1))
else
  printf "  PASS  oi-gate omits fenced ISSUE-EXAMPLE\n"
  PASS=$((PASS+1))
fi

run_stdout_contains "session-init counts only real entries (1 OPEN / 1 resolved)" \
    "$SESSION_INIT" '{}' "1 OPEN" "CLAUDE_PROJECT_DIR=$FIX_ROOT/messy-oi"

# master-plan.md with fenced format reference + real task entries
mkdir -p "$FIX_ROOT/messy-mp/docs"
mkdir -p "$FIX_ROOT/messy-mp/docs/plan"
cat > "$FIX_ROOT/messy-mp/docs/plan/master-plan.md" <<'EOF'
# Master Plan

Phase format reference (do not parse the example phase row):

```
| 99 — Example phase | phase-99-example/ | not-started | 0/3 done | — |
```

## Phases

| Phase | Folder | Status | Tasks | Notes |
|---|---|---|---|---|
| 01 — Real phase one | phase-01-real-one/ | done | 2/2 done | — |
| 02 — Real phase two | phase-02-real-two/ | in-progress | 1/3 done, 1 in-progress | — |

## Running tasks

| Task | Phase | Track | Status |
|---|---|---|---|
| T-003 | 02 | be | in-progress |
EOF

# Expectations: 2 unique task IDs (T-001, T-002), not 3 (T-XXX from fence should be ignored)
run_stdout_contains "session-init counts real phases only (2)" \
    "$SESSION_INIT" '{}' "2 phase(s)" "CLAUDE_PROJECT_DIR=$FIX_ROOT/messy-mp"
# Status mentions: the fenced "99 — Example phase" row should NOT be counted.
# Real phases: 1 done + 1 in-progress; the fenced not-started example must be ignored.
unset CLAUDE_PRIVACY_OK CLAUDE_ORCHESTRATOR CLAUDE_PROJECT_DIR
printf '{}' | CLAUDE_PROJECT_DIR="$FIX_ROOT/messy-mp" node "$SESSION_INIT" >"$STDOUT_TMP" 2>"$STDERR_TMP"
if grep -qE "1 not-started" "$STDOUT_TMP"; then
  printf "  FAIL  session-init must NOT count fenced not-started phase example\n"
  sed 's/^/        stdout: /' "$STDOUT_TMP"
  FAIL=$((FAIL+1))
else
  printf "  PASS  session-init omits fenced not-started phase example\n"
  PASS=$((PASS+1))
fi

# ---------------- markdown-wrapped header parsing (regression tests) ----------------
# The SRS template renders header fields bold: `**Status:** Draft`, `**Last-Updated:** ...`.
# Older hooks rigidly matched `^Status:` and silently missed the bold variant.
# The shared lib/parse-header.cjs helper now powers all header parsing; these tests
# exercise template-style content end-to-end.
echo
echo "markdown-wrapped header parsing:"

# srs-status-guard: bold **Status:** Signed-off → silent (gate open)
mkdir -p "$FIX_ROOT/md-srs-signed/docs"
cat > "$FIX_ROOT/md-srs-signed/docs/SRS.md" <<'EOF'
# [Project Name]: [Feature Title]

**Version:** 1.0
**Domain:** Spectator
**Status:** Signed-off
**Last-Updated:** 2026-05-21
**Signed-off-by:** BA
EOF
run_stdout_silent "srs-status-guard: silent on bold **Status:** Signed-off" \
    "$SRS_GUARD" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-signed"

mkdir -p "$FIX_ROOT/md-srs-long-comment/docs"
LONG_HTML_COMMENT="$(printf '%05000d' 0 | tr '0' 'x')"
cat > "$FIX_ROOT/md-srs-long-comment/docs/SRS.md" <<EOF
# [Project Name]: [Feature Title]

**Version:** 1.5 <!-- $LONG_HTML_COMMENT -->
**Domain:** Spectator
**Status:** Signed-off <!-- FLIPPED Source-Validated -> Signed-off with a long audit note -->
**Signed-off-by:** srs-feasibility-validator
**Workload-Tier:** conservative
EOF
run_stdout_silent "srs-status-guard: silent when comment pushes Status past old scan window" \
    "$SRS_GUARD" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-long-comment"
run_stdout_contains "session-init: reports Status after huge header comment" \
    "$SESSION_INIT" '{}' "SRS: Signed-off" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-long-comment"
run_stdout_contains "session-init: reads Workload-Tier after huge header comment" \
    "$SESSION_INIT" '{}' "Workload tier: conservative (via SRS header)" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-long-comment"

# A long version/audit preamble is still part of the markdown header. It must
# not push bold Status beyond an arbitrary scan window. The conflicting body
# field proves parsing remains header-scoped rather than scanning the whole doc.
mkdir -p "$FIX_ROOT/md-srs-long-preamble/docs"
LONG_VERSION_NOTE="$(printf '%05000d' 0 | tr '0' 'v')"
cat > "$FIX_ROOT/md-srs-long-preamble/docs/SRS.md" <<EOF
# [Project Name]: [Feature Title]

**Version:** 64.0
Version audit trail: $LONG_VERSION_NOTE
**Status:** Signed-off
**Last-Updated:** 2026-08-04

## Historical example

**Status:** Draft
EOF
run_stdout_silent "srs-status-guard: reads bold Status beyond legacy scan window" \
    "$SRS_GUARD" '{}' "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-long-preamble"
run_stdout_contains "session-init: reads Status beyond legacy scan window" \
    "$SESSION_INIT" '{}' "SRS: Signed-off" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-long-preamble"

mkdir -p "$FIX_ROOT/md-srs-body-status-only/docs"
cat > "$FIX_ROOT/md-srs-body-status-only/docs/SRS.md" <<'EOF'
# [Project Name]: [Feature Title]

**Version:** 1.0

## Historical example

**Status:** Signed-off
EOF
run_stdout_contains "srs-status-guard: does not accept a body-only Status" \
    "$SRS_GUARD" '{}' "SRS Status: (missing)" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-body-status-only"

# srs-status-guard: bold **Status:** Draft → emits reminder with parsed status
mkdir -p "$FIX_ROOT/md-srs-draft/docs"
cat > "$FIX_ROOT/md-srs-draft/docs/SRS.md" <<'EOF'
# [Project Name]: [Feature Title]

**Version:** 1.0
**Status:** Draft <!-- Draft | In-Review | Signed-off -->
**Last-Updated:** 2026-05-20
EOF
run_stdout_contains "srs-status-guard: emits parsed bold **Status:** Draft" \
    "$SRS_GUARD" '{}' "SRS Status: Draft" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-draft"
run_stdout_contains "srs-status-guard: parses bold **Last-Updated:** value" \
    "$SRS_GUARD" '{}' "Last-Updated: 2026-05-20" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-draft"

# session-init-summary: bold **Status:** + bold **Last-Updated:** in SRS
run_stdout_contains "session-init: reports bold **Status:** Signed-off" \
    "$SESSION_INIT" '{}' "SRS: Signed-off" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-signed"
run_stdout_contains "session-init: reports bold **Last-Updated:** alongside" \
    "$SESSION_INIT" '{}' "Last-Updated: 2026-05-21" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-srs-signed"

# open-issues-triage-gate: bold - **State:** open variant
mkdir -p "$FIX_ROOT/md-oi/docs"
cat > "$FIX_ROOT/md-oi/docs/open-issues.md" <<'EOF'
# Open Issues

### ISSUE-001 — Bolded state variant
- Date: 2026-05-21T08:00:00Z
- Raised by: ba
- **State:** open

### ISSUE-002 — Unbolded state variant
- Date: 2026-05-21T08:05:00Z
- State: resolved
EOF
run_stdout_contains "oi-gate: detects bold - **State:** open" \
    "$OI_GATE" '{}' "1 open issue(s)" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-oi"
run_stdout_contains "session-init: counts bold + plain State variants" \
    "$SESSION_INIT" '{}' "1 OPEN" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-oi"

# external-integration-adequacy: SRS with bold **Status:** Signed-off should fire gate
mkdir -p "$FIX_ROOT/md-ext-block/docs/external-integrations"
cat > "$FIX_ROOT/md-ext-block/docs/external-integrations/stripe.md" <<'EOF'
# External Integration — Stripe
- **Adequacy:** inadequate
EOF
SRS_MD_SIGNED='{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"# SRS\n\n**Status:** Signed-off\n**Last-Updated:** 2026-05-21\n"}}'
run_exit "ext-adequacy: blocks bold **Status:** Signed-off when inadequate" 2 \
    "$EXT_ADEQUACY" "$SRS_MD_SIGNED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-ext-block"

# external-integration-adequacy: bold **Adequacy:** adequate honored
mkdir -p "$FIX_ROOT/md-ext-allow/docs/external-integrations"
cat > "$FIX_ROOT/md-ext-allow/docs/external-integrations/passport.md" <<'EOF'
# External Integration — Account/Passport
- **Adequacy:** adequate
EOF
run_exit "ext-adequacy: allows bold **Status:** Signed-off when all adequate" 0 \
    "$EXT_ADEQUACY" "$SRS_MD_SIGNED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/md-ext-allow"

# ---------------- srs-design-flow-validator.cjs ----------------
echo
echo "srs-design-flow-validator.cjs:"

srs_payload_from_file() {
  local file="$1"
  python3 - "$file" <<'PY'
import json, sys
content = open(sys.argv[1], encoding='utf-8').read()
print(json.dumps({
  'tool_name': 'Write',
  'tool_input': {'file_path': 'docs/SRS.md', 'content': content}
}))
PY
}

mkdir -p "$FIX_ROOT/srs-flow-ok/docs/requirements/design-extracted" "$FIX_ROOT/srs-flow-ok/docs/uiux/figma-mappings"
cat > "$FIX_ROOT/srs-flow-ok/docs/requirements/design-extracted/abc123-2026-06-04.md" <<'EOF'
# Design-extracted requirements

## Section 6 — Design guideline extraction (Flow A)

- Candidate Design-Guideline: from-figma
EOF
cat > "$FIX_ROOT/srs-flow-ok/docs/uiux/figma-mappings/v1.0.md" <<'EOF'
# Figma to SRS Mapping

- Mapping-Status: qualified

## Mapping Table

| SRS Surface | US/FR ID | Figma Frame | Node ID | Status |
|---|---|---|---|---|
| Login | US-001 | Login | 1:2 | qualified |

## Gaps

### SRS surfaces without Figma match (BLOCKING sign-off)

None

### Figma frames without SRS match (informational)

None

## Decisions awaiting human confirmation

None
EOF
cat > "$FIX_ROOT/srs-flow-ok/payload-valid.md" <<'EOF'
# SRS

**Version:** 1.0
**Status:** Ready-for-Sign-off
**Design-Flow:** A

#### 3.4.1 Design References

Figma-File-URL: https://figma.com/file/abc123/Project?node-id=12%3A0

| Req ID | Surface | Platform | Figma File | Figma Node ID (frame within design page) | Visual-Critical |
|---|---|---|---|---|---|
| US-001 | Login | web | Project | 1:2 | yes |
EOF

mkdir -p "$FIX_ROOT/srs-flow-missing-map/docs/requirements/design-extracted"
cp "$FIX_ROOT/srs-flow-ok/docs/requirements/design-extracted/abc123-2026-06-04.md" \
   "$FIX_ROOT/srs-flow-missing-map/docs/requirements/design-extracted/abc123-2026-06-04.md"

mkdir -p "$FIX_ROOT/srs-flow-gaps/docs/requirements/design-extracted" "$FIX_ROOT/srs-flow-gaps/docs/uiux/figma-mappings"
cp "$FIX_ROOT/srs-flow-ok/docs/requirements/design-extracted/abc123-2026-06-04.md" \
   "$FIX_ROOT/srs-flow-gaps/docs/requirements/design-extracted/abc123-2026-06-04.md"
cat > "$FIX_ROOT/srs-flow-gaps/docs/uiux/figma-mappings/v1.0.md" <<'EOF'
# Figma to SRS Mapping

- Mapping-Status: gaps

## Mapping Table

| SRS Surface | US/FR ID | Figma Frame | Node ID | Status |
|---|---|---|---|---|
| Login | US-001 | (missing) | - | gap-surface |

## Decisions awaiting human confirmation

None
EOF

cat > "$FIX_ROOT/srs-flow-ok/payload-flow-b.md" <<'EOF'
# SRS

**Version:** 1.0
**Status:** Ready-for-Sign-off
**Design-Flow:** B
EOF

cat > "$FIX_ROOT/srs-flow-ok/payload-draft-flow-a.md" <<'EOF'
# SRS

**Version:** 1.0
**Status:** In-Review
**Design-Flow:** A
EOF

run_exit "srs-flow: allows Flow A signoff with extraction and qualified mapping" 0 \
    "$SRS_DESIGN_FLOW" "$(srs_payload_from_file "$FIX_ROOT/srs-flow-ok/payload-valid.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-ok"
run_exit "srs-flow: blocks Flow A signoff when mapping missing" 2 \
    "$SRS_DESIGN_FLOW" "$(srs_payload_from_file "$FIX_ROOT/srs-flow-ok/payload-valid.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-missing-map"
run_exit "srs-flow: blocks Flow A signoff when mapping has gaps" 2 \
    "$SRS_DESIGN_FLOW" "$(srs_payload_from_file "$FIX_ROOT/srs-flow-ok/payload-valid.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-gaps"
run_exit "srs-flow: skips non-Flow-A signoff" 0 \
    "$SRS_DESIGN_FLOW" "$(srs_payload_from_file "$FIX_ROOT/srs-flow-ok/payload-flow-b.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-ok"
run_exit "srs-flow: skips Flow A while still In-Review" 0 \
    "$SRS_DESIGN_FLOW" "$(srs_payload_from_file "$FIX_ROOT/srs-flow-ok/payload-draft-flow-a.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-missing-map"

# === ISSUE-192: a combined Design-Flow must not waive the Flow-A suite ===
# The gate was `value !== 'a' -> exit 0`, and parseHeaderField keeps only the first token,
# so `A+B` / `A/C` skipped every Flow-A check while `A, B` checked only by accident. A mixed
# project (Flow A for pinned surfaces, Flow C per-gap for new ones) is real practice.
mkdir -p "$FIX_ROOT/srs-flow-combo/docs"
srs_flow_case() {  # design-flow value -> payload with a sign-off status and NO Figma evidence
  local f="$FIX_ROOT/srs-flow-combo/p-$(printf '%s' "$1" | tr -c 'A-Za-z0-9' '_').md"
  printf '# SRS\n- Version: 9.9\n- Status: Signed-off\n- Design-Flow: %s\n\nno figma here\n' "$1" > "$f"
  srs_payload_from_file "$f"
}
run_exit "srs-flow: A+B runs the Flow-A checks"  2 "$SRS_DESIGN_FLOW" "$(srs_flow_case 'A+B')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"
run_exit "srs-flow: A/C runs the Flow-A checks"  2 "$SRS_DESIGN_FLOW" "$(srs_flow_case 'A/C')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"
run_exit "srs-flow: A&C runs the Flow-A checks"  2 "$SRS_DESIGN_FLOW" "$(srs_flow_case 'A&C')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"
# Only the PRIMARY value is the flow. A RETIRED Flow A mentioned in prose must not be read
# as active -- the consuming project's real header is exactly this shape.
run_exit "srs-flow: a retired Flow A in prose does not activate the checks" 0 "$SRS_DESIGN_FLOW" \
  "$(srs_flow_case 'C (base), then B per-gap; A retained as historical-map-only.')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"
run_exit "srs-flow: B+C (no A) still skips"      0 "$SRS_DESIGN_FLOW" "$(srs_flow_case 'B+C')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"
run_exit "srs-flow: N/A (no UI surface) still skips" 0 "$SRS_DESIGN_FLOW" "$(srs_flow_case 'N/A')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"
# An unrecognized value fails CLOSED and names itself; skipping would waive the suite silently.
run_exit "srs-flow: an unrecognized value fails closed" 2 "$SRS_DESIGN_FLOW" "$(srs_flow_case 'Mixed (A + C)')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"
run_stderr_contains "srs-flow: the unrecognized block names the value" "$SRS_DESIGN_FLOW" \
  "$(srs_flow_case 'TBD')" "\`Design-Flow: TBD\` is not a recognized value" "CLAUDE_PROJECT_DIR=$FIX_ROOT/srs-flow-combo"

# ---------------- design-substatus-validator.cjs ----------------
echo
echo "design-substatus-validator.cjs:"

task_payload_from_file() {
  local file="$1" task="${2:-T-010}"
  python3 - "$file" "$task" <<'PY'
import json, sys
content = open(sys.argv[1], encoding='utf-8').read()
task = sys.argv[2]
print(json.dumps({
  'tool_name': 'Write',
  'tool_input': {
    'file_path': f'docs/plan/phase-01/tasks/{task}.md',
    'content': content
  }
}))
PY
}

mkdir -p "$FIX_ROOT/design-substatus-ok/docs/uiux/handoffs" "$FIX_ROOT/design-substatus-ok/docs/uiux/completeness-reports"
cat > "$FIX_ROOT/design-substatus-ok/docs/uiux/handoffs/T-010.md" <<'EOF'
# Handoff - T-010

## Design System Source

Token evidence from Figma: colors, typography, spacing, radius.

## Reference Render

| Figma Node ID | Dimensions | SHA-256 |
|---|---|---|
| 1:1 | 1440x900 | abc123 |

## Visual Composition Contract

| Frame | Viewport | Root layout | Layer order |
|---|---|---|---|
| Login | 1440x900 | split | background -> form |

## Asset Export Manifest

| Asset ID | Figma Node ID | Class | Status |
|---|---|---|---|
| AST-001 | 1:3 | background-image | exportable |

## Design Element Manifest

| Manifest ID | Frame / State | Figma Node ID | Role | Visible text / value | Implementation requirement | Test/accessibility hook | Notes |
|---|---|---|---|---|---|---|---|
| DEM-001 | Login / Default | 1:2 | input.field | Email | Render email field | login-email | Static |
EOF
cat > "$FIX_ROOT/design-substatus-ok/docs/uiux/completeness-reports/T-010.md" <<'EOF'
# Design Completeness - T-010

Summary verdict: qualified
EOF
cat > "$FIX_ROOT/design-substatus-ok/docs/uiux/handoffs/T-011.md" <<'EOF'
# Incomplete visual handoff - T-011

## Design System Source

Token evidence from Figma: colors and spacing.

## Design Element Manifest

| Manifest ID | Role |
|---|---|
| DEM-001 | button.action |
EOF
cat > "$FIX_ROOT/design-substatus-ok/docs/uiux/completeness-reports/T-011.md" <<'EOF'
# Design Completeness - T-011

Summary verdict: qualified
EOF
cat > "$FIX_ROOT/design-substatus-ok/docs/uiux/handoffs/T-012.md" <<'EOF'
# Blocked asset handoff - T-012

## Design System Source

Token evidence from Figma: colors and spacing.

## Reference Render

| Figma Node ID | SHA-256 |
|---|---|
| 1:1 | abc123 |

## Visual Composition Contract

| Composition ID | Viewport | Root layout |
|---|---|---|
| CMP-001 | 1440x900 | split |

## Asset Export Manifest

| Asset ID | Figma Node ID | Class | Status |
|---|---|---|---|
| AST-001 | 1:3 | logo | blocked |

## Design Element Manifest

| Manifest ID | Role |
|---|---|
| DEM-001 | button.action |
EOF
cat > "$FIX_ROOT/design-substatus-ok/docs/uiux/completeness-reports/T-012.md" <<'EOF'
# Design Completeness - T-012

Summary verdict: qualified
EOF
cat > "$FIX_ROOT/design-substatus-task-confirmed.md" <<'EOF'
# T-010 - Login

- Phase: phase-01/
- Track: fe
- Status: not-started
- Design sub-status: design-confirmed
EOF
cat > "$FIX_ROOT/design-substatus-task-review.md" <<'EOF'
# T-010 - Login

- Phase: phase-01/
- Track: fe
- Status: not-started
- Design sub-status: design-ready-for-review
EOF
cat > "$FIX_ROOT/design-substatus-task-incomplete-visual.md" <<'EOF'
# T-011 - Incomplete visual contract

- Phase: phase-01/
- Track: fe
- Status: not-started
- Design sub-status: design-confirmed
EOF
cat > "$FIX_ROOT/design-substatus-task-blocked-asset.md" <<'EOF'
# T-012 - Blocked visual asset

- Phase: phase-01/
- Track: fe
- Status: not-started
- Design sub-status: design-confirmed
EOF

mkdir -p "$FIX_ROOT/design-substatus-missing/docs"

run_exit "design-substatus: allows design-confirmed with handoff and qualified report" 0 \
    "$DESIGN_SUBSTATUS" "$(task_payload_from_file "$FIX_ROOT/design-substatus-task-confirmed.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-substatus-ok"
run_exit "design-substatus: blocks handoff missing render/layout/assets" 2 \
    "$DESIGN_SUBSTATUS" "$(task_payload_from_file "$FIX_ROOT/design-substatus-task-incomplete-visual.md" T-011)" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-substatus-ok"
run_exit "design-substatus: blocks unexportable required asset" 2 \
    "$DESIGN_SUBSTATUS" "$(task_payload_from_file "$FIX_ROOT/design-substatus-task-blocked-asset.md" T-012)" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-substatus-ok"
run_exit "design-substatus: blocks design-confirmed when handoff/report missing" 2 \
    "$DESIGN_SUBSTATUS" "$(task_payload_from_file "$FIX_ROOT/design-substatus-task-confirmed.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-substatus-missing"

# === ISSUE-213: read the VERDICT FIELD, and take the LATEST one ===
# hasQualifiedVerdict() returned true on the first line mentioning verdict|summary|status
# plus the word "qualified". T-245's report says `Verdict: unqualified` on line 3 and was
# PASSED through an unrelated `Mapping-Status: qualified` table row. Each variant below
# reuses T-010's valid handoff, so only the completeness report differs.
mk_verdict_fix() {  # name, report-body
  local d="$FIX_ROOT/design-verdict-$1"
  mkdir -p "$d/docs/uiux/handoffs" "$d/docs/uiux/completeness-reports"
  cp "$FIX_ROOT/design-substatus-ok/docs/uiux/handoffs/T-010.md" "$d/docs/uiux/handoffs/T-010.md"
  printf '%s\n' "$2" > "$d/docs/uiux/completeness-reports/T-010.md"
}
mk_verdict_fix t245 '# Completeness - T-010
- **Verdict:** `unqualified`
- **Reason:** F-1 and F-2 fail.

| Claim | Evidence | Holds |
|---|---|---|
| `v1.35.md` is at `Mapping-Status: qualified` | L24 | Yes |'
mk_verdict_fix multirun '# Completeness - T-010
- **Verdict:** `unqualified`

# Run 2 — re-verification after the revise
- **Verdict:** `qualified`'
mk_verdict_fix history '# Completeness - T-010
- **Verdict:** **`qualified`** — **`unqualified` on the first pass; discharged on re-verification.**'
mk_verdict_fix noverdict '# Completeness - T-010
All checks reviewed. Mapping-Status: qualified. Status: qualified.'
DS_CONFIRMED="$(task_payload_from_file "$FIX_ROOT/design-substatus-task-confirmed.md")"
run_exit "design-substatus: blocks an unqualified verdict despite 'Mapping-Status: qualified' (T-245)" 2 \
    "$DESIGN_SUBSTATUS" "$DS_CONFIRMED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-verdict-t245"
run_stderr_contains "design-substatus: the block names the verdict actually recorded" "$DESIGN_SUBSTATUS" \
    "$DS_CONFIRMED" "records the verdict \`unqualified\`" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-verdict-t245"
# BA re-runs APPEND to the same report; the current verdict is the latest one.
run_exit "design-substatus: allows a multi-run report whose latest verdict is qualified" 0 \
    "$DESIGN_SUBSTATUS" "$DS_CONFIRMED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-verdict-multirun"
# The old unqualified-skip rule discarded the very line carrying the verdict.
run_exit "design-substatus: allows a qualified verdict whose line narrates an earlier unqualified pass" 0 \
    "$DESIGN_SUBSTATUS" "$DS_CONFIRMED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-verdict-history"
# Only the Verdict LABEL counts — 'Status: qualified' in prose is not a verdict.
run_exit "design-substatus: blocks a report with no Verdict field" 2 \
    "$DESIGN_SUBSTATUS" "$DS_CONFIRMED" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-verdict-noverdict"
run_stderr_contains "design-substatus: the no-verdict block says so" "$DESIGN_SUBSTATUS" \
    "$DS_CONFIRMED" "has no Verdict field" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-verdict-noverdict"
# === Design lineage: the handoff and its report belong to the design task ===
ds_lineage() {  # $1 lineage value
  printf '%s\n' '# T-020 - Login build' '' '- Track: fe' '- Status: not-started' '- Design sub-status: design-confirmed' "- Design lineage: $1" > "$FIX_ROOT/design-substatus-task-lineage.md"
  task_payload_from_file "$FIX_ROOT/design-substatus-task-lineage.md" T-020
}
DS_OK="CLAUDE_PROJECT_DIR=$FIX_ROOT/design-substatus-ok"
run_exit "design-substatus: handoff-only lineage to a complete record allows" 0 "$DESIGN_SUBSTATUS" "$(ds_lineage 'T-010 (handoff only)')" "$DS_OK"
run_exit "design-substatus: full lineage to a complete record allows" 0 "$DESIGN_SUBSTATUS" "$(ds_lineage 'T-010')" "$DS_OK"
run_exit "design-substatus: lineage to an incomplete handoff blocks" 2 "$DESIGN_SUBSTATUS" "$(ds_lineage 'T-011 (handoff only)')" "$DS_OK"
run_exit "design-substatus: lineage to a missing record blocks" 2 "$DESIGN_SUBSTATUS" "$(ds_lineage 'T-099 (handoff only)')" "$DS_OK"
run_exit "design-substatus: self-referencing lineage falls back and blocks" 2 "$DESIGN_SUBSTATUS" "$(ds_lineage 'T-020 (handoff only)')" "$DS_OK"
run_exit "design-substatus: lineage does not excuse an unqualified report" 2 "$DESIGN_SUBSTATUS" "$(ds_lineage 'T-010 (handoff only)')" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-verdict-t245"
run_stderr_contains "design-substatus: lineage block names the origin record" "$DESIGN_SUBSTATUS" "$(ds_lineage 'T-099 (handoff only)')" "docs/uiux/handoffs/T-099.md" "$DS_OK"
run_exit "design-substatus: skips non-confirmed design sub-status" 0 \
    "$DESIGN_SUBSTATUS" "$(task_payload_from_file "$FIX_ROOT/design-substatus-task-review.md")" "CLAUDE_PROJECT_DIR=$FIX_ROOT/design-substatus-missing"

# ============== Bug 6: integration-dod-validator ==============
INT_DOD_FIX="$(mktemp -d)"
INT_DOD_TP="docs/plan/phase-02-worker-core/tasks/T-100.md"

# 1. be+fe task with integration DoD → PASS
run_exit "int-dod: be+fe with integration DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Cross-track auth\n\n- Phase: phase-02-worker-core/\n- Track: be+fe\n- DoD: Login round-trip verified by integration test; API contract Frozen; FE renders per handoff\n- Dependencies: T-005, T-006, T-010, T-019\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 2. be+fe task WITHOUT integration DoD → BLOCK
run_exit "int-dod: be+fe without integration DoD blocks" 2 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Cross-track auth\n\n- Phase: phase-02-worker-core/\n- Track: be+fe\n- DoD: Unit tests pass; API contract Frozen; FE renders per handoff\n- Dependencies: T-005, T-006, T-010, T-019\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 3. be task with >=4 deps and integration DoD → PASS
run_exit "int-dod: >=4 deps with integration DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Worker pool\n\n- Phase: phase-02-worker-core/\n- Track: be\n- DoD: Integration test: with WORKER_CONCURRENCY=4 and 20-repo fixture; all 19 successful repos land in repository_sync_logs\n- Dependencies: T-011, T-012, T-013, T-014, T-015, T-016, T-017\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 4. be task with >=4 deps and NO integration DoD → BLOCK
run_exit "int-dod: >=4 deps without integration DoD blocks" 2 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Worker pool\n\n- Phase: phase-02-worker-core/\n- Track: be\n- DoD: All retry/error paths covered by unit tests with fetch mocking\n- Dependencies: T-011, T-012, T-013, T-014, T-015, T-016, T-017\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 5. be task with <4 deps and no integration DoD → PASS (not glue)
run_exit "int-dod: <4 deps be task without integration DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — GitLab client\n\n- Phase: phase-02-worker-core/\n- Track: be\n- DoD: All retry/error paths covered by unit tests with fetch mocking\n- Dependencies: T-002\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 6. fe task with <4 deps and no integration DoD → PASS
run_exit "int-dod: fe task without integration DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Login page\n\n- Phase: phase-04-frontend-foundation/\n- Track: fe\n- DoD: Renders per handoff; unit tests pass; accessibility audit clean\n- Dependencies: T-033\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 7. infra task with >=4 deps and integration DoD → PASS
run_exit "int-dod: infra >=4 deps with smoke DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — CI pipeline\n\n- Phase: phase-01-foundation-infra/\n- Track: infra\n- DoD: Smoke test verifies pipeline end-to-end from commit to deploy\n- Dependencies: T-001, T-002, T-003, T-004\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 8. infra task with >=4 deps and no integration DoD → BLOCK
run_exit "int-dod: infra >=4 deps without integration DoD blocks" 2 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — CI pipeline\n\n- Phase: phase-01-foundation-infra/\n- Track: infra\n- DoD: Unit tests pass; lint clean; no console errors\n- Dependencies: T-001, T-002, T-003, T-004\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 9. qa task (no deps, no integration DoD) → PASS
run_exit "int-dod: qa task without integration DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Final QA sweep\n\n- Phase: phase-06-qa-and-hardening/\n- Track: qa\n- DoD: All by-us TCs pass; coverage gap report clean\n- Dependencies: none\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 10. Write to non-task-file path → PASS
run_exit "int-dod: non-task-file path passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/SRS.md","content":"Status: Signed-off"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 11. Read tool → PASS
run_exit "int-dod: Read tool passes" 0 \
    "$INT_DOD" '{"tool_name":"Read","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 12. Empty stdin → PASS
run_exit "int-dod: empty stdin passes" 0 "$INT_DOD" '' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 13. Malformed JSON → PASS (fail open)
run_exit "int-dod: malformed JSON passes (fail open)" 0 "$INT_DOD" 'not-json' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 14. be+fe task with bold **Track:** → BLOCK (bold variant)
run_exit "int-dod: bold **Track:** be+fe without integration DoD blocks" 2 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Cross-track feature\n\n- Phase: phase-02-worker-core/\n- **Track:** be+fe\n- **DoD:** Unit tests pass; API contract Frozen; FE renders per handoff\n- Dependencies: T-005, T-006\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 15. Multi-line DoD with integration on continuation line → PASS
run_exit "int-dod: multi-line DoD with integration on continuation passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Worker pool\n\n- Phase: phase-02-worker-core/\n- Track: be\n- DoD: A WorkerPool module implements FR-006.\n  (1) Per-repo error isolation.\n  (2) Integration test: 4 concurrent repos verified end-to-end.\n- Dependencies: T-011, T-012, T-013, T-014\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 16. Task with no DoD field → PASS (fail open)
run_exit "int-dod: no DoD field passes (fail open)" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Minimal task\n\n- Phase: phase-02-worker-core/\n- Track: be\n- Dependencies: T-002, T-005, T-006, T-010\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 17. be+fe with "e2e" in DoD → PASS (e2e pattern)
run_exit "int-dod: be+fe with e2e in DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Cross-track auth\n\n- Phase: phase-02-worker-core/\n- Track: be+fe\n- DoD: e2e login round-trip verified; contract Frozen\n- Dependencies: T-005, T-006\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 18. be+fe with "smoke" in DoD → PASS (smoke pattern)
run_exit "int-dod: be+fe with smoke in DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Cross-track auth\n\n- Phase: phase-02-worker-core/\n- Track: be+fe\n- DoD: Smoke test verifies full auth flow end-to-end\n- Dependencies: T-005, T-006\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 19. >=4 deps with "cross-component" → PASS
run_exit "int-dod: >=4 deps with cross-component in DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Worker pipeline\n\n- Phase: phase-02-worker-core/\n- Track: be\n- DoD: Cross-component verification: worker pipeline runs from env to migrations to scoring\n- Dependencies: T-002, T-005, T-006, T-010\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 20. >=4 deps with "contract verified" → PASS
run_exit "int-dod: >=4 deps with contract verified in DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — API backend\n\n- Phase: phase-03-api-ui-backend/\n- Track: be\n- DoD: API contract verified against FE consumption; unit tests pass\n- Dependencies: T-021, T-022, T-023, T-024\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 21. be+fe with "end-to-end" → PASS
run_exit "int-dod: be+fe with end-to-end in DoD passes" 0 \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Cross-track feature\n\n- Phase: phase-02-worker-core/\n- Track: be+fe\n- DoD: End-to-end verification: login + render round-trip complete\n- Dependencies: T-005, T-006\n"}}' "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# 22. be+fe with only "unit tests" in DoD → BLOCK (stderr mentions integration patterns)
run_stderr_contains "int-dod: be+fe block stderr mentions integration patterns" \
    "$INT_DOD" '{"tool_name":"Write","tool_input":{"file_path":"docs/plan/phase-02-worker-core/tasks/T-100.md","content":"# T-100 — Feature\n\n- Phase: phase-02-worker-core/\n- Track: be+fe\n- DoD: Unit tests pass; lint clean\n- Dependencies: T-005, T-006\n"}}' "integration" "CLAUDE_PROJECT_DIR=$INT_DOD_FIX"

# ---------------- docker-scope-guard.cjs ----------------
echo
echo "docker-scope-guard.cjs:"

PSLUG="CLAUDE_PROJECT_SLUG=stats-overflow"

db() {
  printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"
}

# Allow cases
run_exit "allows docker ps (read)" 0 "$DOCKER_GUARD" "$(db 'docker ps')" "$PSLUG"
run_exit "allows docker inspect arbitrary container (read)" 0 "$DOCKER_GUARD" "$(db 'docker inspect some-other-redis')" "$PSLUG"
run_exit "allows docker logs arbitrary container (read)" 0 "$DOCKER_GUARD" "$(db 'docker logs my-mate-postgres')" "$PSLUG"
run_exit "allows docker network ls (read)" 0 "$DOCKER_GUARD" "$(db 'docker network ls')" "$PSLUG"
run_exit "allows docker volume inspect (read)" 0 "$DOCKER_GUARD" "$(db 'docker volume inspect somevol')" "$PSLUG"
run_exit "allows compose up with -p slug" 0 "$DOCKER_GUARD" "$(db 'docker compose -p stats-overflow up -d')" "$PSLUG"
run_exit "allows compose down with -p slug" 0 "$DOCKER_GUARD" "$(db 'docker compose -p stats-overflow down')" "$PSLUG"
run_exit "allows docker stop of scoped container" 0 "$DOCKER_GUARD" "$(db 'docker stop stats-overflow-api-1')" "$PSLUG"
run_exit "allows docker rm of scoped container" 0 "$DOCKER_GUARD" "$(db 'docker rm stats-overflow-db-1')" "$PSLUG"
run_exit "allows docker exec scoped container with command args" 0 "$DOCKER_GUARD" "$(db 'docker exec stats-overflow-api-1 cat /app/.next/server/app/page.js')" "$PSLUG"
run_exit "allows docker exec scoped container with option values" 0 "$DOCKER_GUARD" "$(db 'docker exec -u root -w /app stats-overflow-api-1 grep -R admin .')" "$PSLUG"
run_exit "allows docker cp from scoped container to host path" 0 "$DOCKER_GUARD" "$(db 'docker cp stats-overflow-api-1:/app/.next/server/app/page.js ./page.js')" "$PSLUG"
run_exit "allows docker cp from host path to scoped container" 0 "$DOCKER_GUARD" "$(db 'docker cp ./page.js stats-overflow-api-1:/tmp/page.js')" "$PSLUG"
run_exit "allows non-docker command" 0 "$DOCKER_GUARD" "$(db 'ls -la')" "$PSLUG"
run_exit "allows docker build (local image cache only)" 0 "$DOCKER_GUARD" "$(db 'docker build -t foo .')" "$PSLUG"

# Block cases
run_exit "blocks docker system prune" 2 "$DOCKER_GUARD" "$(db 'docker system prune -f')" "$PSLUG"
run_exit "blocks docker volume prune" 2 "$DOCKER_GUARD" "$(db 'docker volume prune -f')" "$PSLUG"
run_exit "blocks docker network prune" 2 "$DOCKER_GUARD" "$(db 'docker network prune -f')" "$PSLUG"
run_exit "blocks docker container prune" 2 "$DOCKER_GUARD" "$(db 'docker container prune')" "$PSLUG"
run_exit "blocks docker image prune" 2 "$DOCKER_GUARD" "$(db 'docker image prune -a')" "$PSLUG"
run_exit 'blocks docker rm -f $(docker ps -q)' 2 "$DOCKER_GUARD" "$(db 'docker rm -f $(docker ps -q)')" "$PSLUG"
run_exit 'blocks docker stop $(docker ps -q)' 2 "$DOCKER_GUARD" "$(db 'docker stop $(docker ps -q)')" "$PSLUG"
run_exit "blocks compose down on other project" 2 "$DOCKER_GUARD" "$(db 'docker compose -p somebody-elses-thing down')" "$PSLUG"
run_exit "blocks compose down without -p" 2 "$DOCKER_GUARD" "$(db 'docker compose down')" "$PSLUG"
run_exit "blocks compose up without -p" 2 "$DOCKER_GUARD" "$(db 'docker compose up -d')" "$PSLUG"
run_exit "blocks docker stop of unscoped container" 2 "$DOCKER_GUARD" "$(db 'docker stop my-personal-postgres')" "$PSLUG"
run_exit "blocks docker rm of unscoped container" 2 "$DOCKER_GUARD" "$(db 'docker rm someone-else-redis-1')" "$PSLUG"
run_exit "blocks docker exec unscoped container but ignores command args" 2 "$DOCKER_GUARD" "$(db 'docker exec other-api-1 cat /app/file.js')" "$PSLUG"
run_exit "blocks docker cp from unscoped container but ignores host destination" 2 "$DOCKER_GUARD" "$(db 'docker cp other-api-1:/app/file.js ./file.js')" "$PSLUG"
run_exit "blocks docker cp into unscoped container but ignores host source" 2 "$DOCKER_GUARD" "$(db 'docker cp ./file.js other-api-1:/tmp/file.js')" "$PSLUG"
run_exit "blocks docker volume rm unscoped" 2 "$DOCKER_GUARD" "$(db 'docker volume rm someones-data')" "$PSLUG"

# Escape hatch
run_exit "allows when CLAUDE_SKIP_DOCKER_SCOPE_CHECK=1" 0 "$DOCKER_GUARD" "$(db 'docker system prune -f')" "CLAUDE_SKIP_DOCKER_SCOPE_CHECK=1"

# Non-trigger
run_exit "ignores non-Bash tool (docker-guard)" 0 "$DOCKER_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"x","content":""}}' "$PSLUG"
run_exit "ignores empty stdin (docker-guard)" 0 "$DOCKER_GUARD" ''
run_exit "ignores malformed JSON (docker-guard)" 0 "$DOCKER_GUARD" 'not json'

# ISSUE-206(2): patterns are checked per simple command, never across one. The
# `-a` of a LATER `docker ps -a` is not a flag of an earlier scoped `docker rm`;
# and every docker invocation in a compound line is checked, not just the first.
dbj() { printf '{"tool_name":"Bash","tool_input":{"command":%s}%s}' "$(node -e 'process.stdout.write(JSON.stringify(process.argv[1]))' "$1")" "${2:+,\"cwd\":\"$2\"}"; }
run_exit "docker: scoped rm then 'docker ps -a' is allowed (ISSUE-206)"   0 "$DOCKER_GUARD" "$(dbj 'docker rm stats-overflow-web-1 && docker ps -a')" "$PSLUG"
run_exit "docker: a SECOND out-of-scope docker call is checked"          2 "$DOCKER_GUARD" "$(dbj 'docker ps && docker rm other-project-db')" "$PSLUG"
run_exit "docker: rm \$(docker ps -aq) still refused (substitution kept)" 2 "$DOCKER_GUARD" "$(dbj 'docker rm $(docker ps -aq)')" "$PSLUG"
run_exit "docker: rm --all in the SAME command still refused"             2 "$DOCKER_GUARD" "$(dbj 'docker rm --all')" "$PSLUG"
run_exit "docker: a quoted && does not split"                             2 "$DOCKER_GUARD" "$(dbj 'docker rm "other && x"')" "$PSLUG"
run_exit "docker: 2>&1 is a redirection, not a container name"            0 "$DOCKER_GUARD" "$(dbj 'docker rm stats-overflow-web-1 2>&1')" "$PSLUG"
run_exit "docker: redirection does not hide an out-of-scope target"       2 "$DOCKER_GUARD" "$(dbj 'docker rm other-db 2>&1')" "$PSLUG"
# ISSUE-185: inside an agent worktree the slug is the PROJECT, not the worktree.
run_exit "docker: slug from the project root, not the worktree name (ISSUE-185)" 0 "$DOCKER_GUARD" \
  "$(dbj 'docker rm 4run-db-1' '/Users/v/4Run/.worktrees/qa-exec-t-222b')" "CLAUDE_PROJECT_DIR=/Users/v/4Run/.worktrees/qa-exec-t-222b"
run_exit "docker: worktree-cwd event with no project dir resolves the root too" 0 "$DOCKER_GUARD" \
  "$(dbj 'docker rm 4run-db-1' '/Users/v/4Run/.worktrees/qa-exec-t-222b')"
run_exit "docker: worktree scoping does not widen to other projects"      2 "$DOCKER_GUARD" \
  "$(dbj 'docker rm other-db-1' '/Users/v/4Run/.worktrees/qa-exec-t-222b')"
run_stderr_contains "docker: the hatch message states launch-env, not export (ISSUE-206(1))" "$DOCKER_GUARD" \
  "$(dbj 'docker rm other-db-1')" "LAUNCHED with" "$PSLUG"

# ---------------- source-code-write-guard.cjs ----------------
echo
echo "source-code-write-guard.cjs:"

# New semantics (block-by-default, inverted from kit v0.2 first draft):
#   - Default (no env): source-code paths → BLOCK; everything else → ALLOW
#   - Path inside .worktrees/<*>/ (sub-agent context) → ALLOW
#   - CLAUDE_ALLOW_ORCHESTRATOR_CODE=1 (escape hatch) → ALLOW with warning
# The legacy CLAUDE_ORCHESTRATOR=1 env var has no effect on this hook; it's
# preserved only for master-plan-write-guard + plan-consistency-validator
# (different vouched-writer semantics).

w() {
  printf '{"tool_name":"Write","tool_input":{"file_path":"%s","content":"x"}}' "$1"
}
e() {
  printf '{"tool_name":"Edit","tool_input":{"file_path":"%s","old_string":"a","new_string":"b"}}' "$1"
}

# === Block cases (Orchestrator context = default, no env, main-repo source paths) ===
run_exit "blocks Write to src/ TS file (default)"           2 "$SRC_GUARD" "$(w 'src/api/handler.ts')"
run_exit "blocks Edit to src/ TS file (default)"            2 "$SRC_GUARD" "$(e 'src/api/handler.ts')"
run_exit "blocks Write to nested */src/ path"               2 "$SRC_GUARD" "$(w 'server/src/routes/auth.ts')"
run_exit "blocks Write to packages/*/src/ path"             2 "$SRC_GUARD" "$(w 'packages/lib/src/index.ts')"
run_exit "blocks Write to Python src/ file"                 2 "$SRC_GUARD" "$(w 'src/workers/sync.py')"
run_exit "blocks Write to Go src/ file"                     2 "$SRC_GUARD" "$(w 'src/main.go')"
run_exit "blocks Write to Java src/ file"                   2 "$SRC_GUARD" "$(w 'app/src/main/java/com/example/App.java')"
run_exit "blocks Write to React component"                  2 "$SRC_GUARD" "$(w 'web/src/components/Button.tsx')"
run_exit "blocks Write to e2e spec"                         2 "$SRC_GUARD" "$(w 'e2e/spectator-join.spec.ts')"

# === QA-Author executable specs are role-owned, not "source code" ===
# A case pack has two halves in different trees: the case docs under docs/test-cases/
# and the executable specs that drive them. isE2ESpecPath() classified the spec half as
# source, so a logically isolated QA-Author dispatch could land its case pack and NOT its
# spec (hit on T-248; earlier on T-219/T-220, where 27 written specs were stranded).
# isSourceCodePath() now consults the ownership map, which already decided who owns these.
#
# Note the asymmetry this closes: isE2ESpecPath is an EXEMPTION in layoutViolation() (the
# worktree-relative check) but a POSITIVE match here, so an e2e spec in the shared tree
# counted as source while the same spec inside a worktree did not.
run_exit "src-guard: allows Playwright by-us spec (QA-Author-owned)"   0 "$SRC_GUARD" "$(w 'frontend/admin-web/e2e/specs/by-us/us-044.spec.ts')"
run_exit "src-guard: allows Playwright by-task spec (QA-Author-owned)" 0 "$SRC_GUARD" "$(w 'frontend/admin-web/e2e/specs/by-task/T-248.spec.ts')"
run_exit "src-guard: allows Flutter by_us spec (QA-Author-owned)"      0 "$SRC_GUARD" "$(w 'integration_test/by_us/us_002_plan_adopt_test.dart')"
# The exemption is scoped to the two per-mode pack directories. An e2e spec that is not
# part of a pack is still source, so the ownership map cannot be used to launder one.
run_exit "src-guard: still blocks non-pack e2e spec"                   2 "$SRC_GUARD" "$(w 'frontend/admin-web/e2e/specs/smoke.spec.ts')"
run_exit "src-guard: still blocks app source under lib/src"            2 "$SRC_GUARD" "$(w 'lib/src/main.dart')"
run_exit "blocks Write to Rust src/ file"                   2 "$SRC_GUARD" "$(w 'crates/api/src/lib.rs')"
run_exit "blocks absolute main-repo path"                   2 "$SRC_GUARD" "$(w '/Users/viet/repo/src/api/handler.ts')"

# === Allow cases (non-source paths anywhere) ===
run_exit "allows Write to docs/"                            0 "$SRC_GUARD" "$(w 'docs/SRS.md')"
run_exit "allows Write to docs/plan/"                       0 "$SRC_GUARD" "$(w 'docs/plan/master-plan.md')"
run_exit "allows Write to .claude/"                         0 "$SRC_GUARD" "$(w '.claude/agents/ba.md')"
run_exit "allows Write to node_modules/"                    0 "$SRC_GUARD" "$(w 'node_modules/foo/src/index.ts')"
run_exit "allows Write to dist/"                            0 "$SRC_GUARD" "$(w 'dist/bundle.js')"
run_exit "allows Write to build/"                           0 "$SRC_GUARD" "$(w 'build/main.go')"
run_exit "allows Write to migration SQL"                    0 "$SRC_GUARD" "$(w 'db/migrations/001-init.sql')"
run_exit "allows Write to root config JSON"                 0 "$SRC_GUARD" "$(w 'package.json')"
run_exit "allows Write to src/ non-code (JSON)"             0 "$SRC_GUARD" "$(w 'src/config/defaults.json')"

# === Sub-agent context — paths inside .worktrees/<role>-<task-id>/ ===
run_exit "allows sub-agent Write to .worktrees/ backend src" 0 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-001/backend/src/api/handler.ts')"
run_exit "allows sub-agent Edit to .worktrees/ e2e spec"    0 "$SRC_GUARD" "$(e '.worktrees/fe-dev-T-002/e2e/foo.spec.ts')"
run_exit "allows sub-agent Write to .worktrees/ Java file"  0 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-003/backend/src/main/java/A.java')"
run_exit "allows sub-agent Write to .worktrees/ nested src" 0 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-004/backend/service/src/routes/auth.ts')"
run_exit "allows absolute worktree path"                    0 "$SRC_GUARD" "$(w '/Users/viet/repo/.worktrees/be-dev-T-001/backend/src/api/handler.ts')"

# === Escape hatch ===
run_exit "allows when CLAUDE_ALLOW_ORCHESTRATOR_CODE=1"     0 "$SRC_GUARD" "$(w 'src/api/handler.ts')" "CLAUDE_ALLOW_ORCHESTRATOR_CODE=1"
run_exit "escape hatch overrides everything"                0 "$SRC_GUARD" "$(w 'src/main.go')" "CLAUDE_ALLOW_ORCHESTRATOR_CODE=1"

# === Custom dirs via env ===
run_exit "blocks Write to custom dir worker/"               2 "$SRC_GUARD" "$(w 'worker/lib/main.ts')" "CLAUDE_SOURCE_CODE_DIRS=worker/lib"
run_exit "allows non-source ext under custom dir"           0 "$SRC_GUARD" "$(w 'worker/lib/config.json')" "CLAUDE_SOURCE_CODE_DIRS=worker/lib"
run_exit "allows custom dir inside worktree"                0 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-001/worker/lib/main.ts')" "CLAUDE_SOURCE_CODE_DIRS=worker/lib"

# === Legacy env var has no effect on this hook ===
run_exit "CLAUDE_ORCHESTRATOR=1 does NOT enable bypass"     2 "$SRC_GUARD" "$(w 'src/api/handler.ts')" ""
run_exit "CLAUDE_ORCHESTRATOR not-set still blocks src/"    2 "$SRC_GUARD" "$(w 'src/api/handler.ts')"

# === Non-trigger cases ===
run_exit "ignores non-Write/Edit tool"                      0 "$SRC_GUARD" '{"tool_name":"Read","tool_input":{"file_path":"src/api/handler.ts"}}'
run_exit "ignores non-Write tool (Bash)"                    0 "$SRC_GUARD" '{"tool_name":"Bash","tool_input":{"command":"echo > src/foo.ts"}}'
run_exit "ignores empty stdin (src-guard)"                  0 "$SRC_GUARD" ''
run_exit "ignores malformed JSON (src-guard)"               0 "$SRC_GUARD" 'not json'

# === Worktree well-formedness (tightened) ===
run_exit "blocks worktree traversal escape to root src"     2 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-001/../../src/x.ts')"
run_exit "blocks traversal escape (abs worktree)"           2 "$SRC_GUARD" "$(w '/repo/.worktrees/be-dev-T-001/../../../src/x.ts')"
run_exit "allows deep well-formed worktree src write"       0 "$SRC_GUARD" "$(w '.worktrees/fe-dev-T-009/frontend/web/src/pages/Home.tsx')"

# === Source-layout enforcement (frontend/ + backend/ roots; SRS §3.4.5) ===
run_exit "layout: allows frontend/ single-app root"        0 "$SRC_GUARD" "$(w '.worktrees/fe-dev-T-1/frontend/src/App.tsx')"
run_exit "layout: allows backend/ single-service root"     0 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-1/backend/src/main.go')"
run_exit "layout: allows frontend/<app>/ multi-app"        0 "$SRC_GUARD" "$(w '.worktrees/fe-dev-T-1/frontend/admin/src/App.tsx')"
run_exit "layout: blocks legacy web/src in worktree"       2 "$SRC_GUARD" "$(w '.worktrees/fe-dev-T-1/web/src/App.tsx')"
run_exit "layout: blocks legacy server/src in worktree"    2 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-1/server/src/x.ts')"
run_exit "layout: blocks repo-root src/ in worktree"       2 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-1/src/index.ts')"
run_exit "layout: allows e2e spec (test, exempt)"          0 "$SRC_GUARD" "$(e '.worktrees/qa-exec-T-1/e2e/specs/a.spec.ts')"
run_exit "layout: allows sql config under backend/"        0 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-1/backend/migrations/001.sql')"
run_exit "layout: skip-check allows non-root src"          0 "$SRC_GUARD" "$(w '.worktrees/fe-dev-T-1/web/src/App.tsx')" "CLAUDE_SKIP_SOURCE_LAYOUT_CHECK=1"
run_exit "layout: env-declared extra root allowed"         0 "$SRC_GUARD" "$(w '.worktrees/be-dev-T-1/packages/lib/src/i.ts')" "CLAUDE_SOURCE_CODE_DIRS=packages"

# ---------------- orchestrator-write-guard.cjs ----------------
echo
echo "orchestrator-write-guard.cjs:"

# Helpers reuse w() / e() defined above for source-code-write-guard.

# === Allow-list: Orchestrator-legitimate writes (default, no env) ===
run_exit "orch-write: allows docs/plan/master-plan.md"        0 "$ORCH_WRITE_GUARD" "$(w 'docs/plan/master-plan.md')"
run_exit "orch-write: allows docs/plan/phase-01/phase.md"     0 "$ORCH_WRITE_GUARD" "$(w 'docs/plan/phase-01-foundation/phase.md')"
run_exit "orch-write: allows docs/plan/.../tasks/T-001.md"    0 "$ORCH_WRITE_GUARD" "$(w 'docs/plan/phase-01-foundation/tasks/T-001.md')"
run_exit "orch-write: allows docs/open-issues.md"             0 "$ORCH_WRITE_GUARD" "$(w 'docs/open-issues.md')"
run_exit "orch-write: allows docs/iteration-plan/v3.md"       0 "$ORCH_WRITE_GUARD" "$(w 'docs/iteration-plan/v3.md')"
run_exit "orch-write: allows .claude/agents/ba.md"            0 "$ORCH_WRITE_GUARD" "$(w '.claude/agents/ba.md')"
# Default config dir only: this passes because the path happens to contain a
# `/.claude/` segment and is rescued by the kit-internal row — NOT because the
# guard understands Claude Code's config dir. The relocated-config-dir cases in
# the jurisdiction block below are the ones that actually cover this facility.
run_exit "orch-write: allows absolute Claude memory path (via .claude/ segment)" 0 "$ORCH_WRITE_GUARD" "$(w '/Users/test/.claude/projects/repo/memory/MEMORY.md')"
run_exit "orch-write: allows .claude/rules/foo.md"            0 "$ORCH_WRITE_GUARD" "$(w '.claude/rules/foo.md')"
run_exit "orch-write: allows .claude/hooks/bar.cjs"           0 "$ORCH_WRITE_GUARD" "$(w '.claude/hooks/bar.cjs')"
run_exit "orch-write: allows CLAUDE.md"                       0 "$ORCH_WRITE_GUARD" "$(w 'CLAUDE.md')"
run_exit "orch-write: allows RELEASE-NOTES.md"                0 "$ORCH_WRITE_GUARD" "$(w 'RELEASE-NOTES.md')"
run_exit "orch-write: allows RELEASE-NOTES-v0.3.md"           0 "$ORCH_WRITE_GUARD" "$(w 'RELEASE-NOTES-v0.3.md')"
run_exit "orch-write: allows .gitignore"                      0 "$ORCH_WRITE_GUARD" "$(w '.gitignore')"
run_exit "orch-write: allows absolute docs/plan/ path"        0 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/repo/docs/plan/master-plan.md')"
run_exit "orch-write: allows absolute .claude/ path"          0 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/repo/.claude/agents/ba.md')"

# === Block: role-owned docs/ artifacts (Orchestrator overreach) ===
run_exit "orch-write: allows docs/SRS.md (BA-owned)"           0 "$ORCH_WRITE_GUARD" "$(w 'docs/SRS.md')"
run_exit "orch-write: allows docs/user-stories/US-001.md (BA-owned)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/user-stories/US-001.md')"
run_exit "orch-write: allows docs/frs/FR-001.md (BA-owned)"         0 "$ORCH_WRITE_GUARD" "$(w 'docs/frs/FR-001.md')"
run_exit "orch-write: allows docs/architecture.md (SA-owned)"       0 "$ORCH_WRITE_GUARD" "$(w 'docs/architecture.md')"
run_exit "orch-write: allows docs/decisions/ADR-0001.md (SA-owned)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/decisions/ADR-0001.md')"
run_exit "orch-write: allows docs/api-contracts/auth.md (BE Dev-owned)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/api-contracts/auth-login.md')"
run_exit "orch-write: allows docs/test-cases/by-us/... (QA-Author-owned)"      0 "$ORCH_WRITE_GUARD" "$(w 'docs/test-cases/by-us/US-001/functional.md')"
run_exit "orch-write: allows docs/qa-reports/T-001.md (QA-Exec-owned)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/qa-reports/T-001.md')"
run_exit "orch-write: allows docs/deploy-reports/T-001.md (DevOps-owned)"    0 "$ORCH_WRITE_GUARD" "$(w 'docs/deploy-reports/T-001.md')"
run_exit "orch-write: allows docs/uiux/handoffs/T-001.md (Designer-owned)"     0 "$ORCH_WRITE_GUARD" "$(w 'docs/uiux/handoffs/T-001.md')"
run_exit "orch-write: allows docs/instrumentation-contract.md (SA-owned)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/instrumentation-contract.md')"
run_exit "orch-write: allows docs/external-integrations/foo.md (BA+SA-owned)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/external-integrations/account-passport.md')"
run_exit "orch-write: allows docs/research-reports/foo.md (Researcher-owned)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/research-reports/event-loop.md')"
run_exit "orch-write: allows docs/debug-reports/foo.md (Debugger-owned)"  0 "$ORCH_WRITE_GUARD" "$(w 'docs/debug-reports/api-500.md')"
run_exit "orch-write: allows docs/code-reviews/foo.md (Code Reviewer-owned)"   0 "$ORCH_WRITE_GUARD" "$(w 'docs/code-reviews/T-001.md')"

# === Block: project root files (DevOps / Dev territory) ===
run_exit "orch-write: allows package.json (BE/FE Dev-owned project-root-config)"            0 "$ORCH_WRITE_GUARD" "$(w 'package.json')"
run_exit "orch-write: allows Dockerfile (DevOps-owned project-root-config)"             0 "$ORCH_WRITE_GUARD" "$(w 'Dockerfile')"
run_exit "orch-write: allows docker-compose.yml (DevOps-owned)"     0 "$ORCH_WRITE_GUARD" "$(w 'docker-compose.yml')"
run_exit "orch-write: blocks .env"                            2 "$ORCH_WRITE_GUARD" "$(w '.env')"
run_exit "orch-write: allows tsconfig.json (FE/BE Dev-owned)"                   0 "$ORCH_WRITE_GUARD" "$(w 'tsconfig.json')"
run_exit "orch-write: allows Cargo.toml (BE Dev-owned)"                      0 "$ORCH_WRITE_GUARD" "$(w 'Cargo.toml')"

# === Jurisdiction: paths outside CLAUDE_PROJECT_DIR are not this guard's business ===
# Regression for the blocked memory write: Claude Code's per-user state under
# $CLAUDE_CONFIG_DIR/projects/... is not a project file and no kit role owns it.
# With the config dir relocated there is no `/.claude/` segment to rescue it, so
# before the jurisdiction check it fell through to unrecognized-path and blocked.
PROJ="CLAUDE_PROJECT_DIR=/Users/viet/repo"
run_exit "orch-write: allows relocated config-dir memory write (outside root)" 0 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/.config/claude/projects/repo/memory/MEMORY.md')" "$PROJ"
run_exit "orch-write: allows any user-global path outside root (cache)"        0 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/.cache/some-tool/state.json')" "$PROJ"
run_exit "orch-write: allows /tmp scratch outside root"                        0 "$ORCH_WRITE_GUARD" "$(w '/tmp/scratch/notes.md')" "$PROJ"

# Fail-closed: with no CLAUDE_PROJECT_DIR the root cannot be determined, so the
# check is skipped entirely and the prior classification stands. The guard must
# never widen just because it could not locate the project.
run_exit "orch-write: blocks unrecognized absolute path when root unset"        2 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/.config/claude/projects/repo/memory/MEMORY.md')"

# The check must not widen anything INSIDE the root.
run_exit "orch-write: still blocks unrecognized in-root path with root set"     2 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/repo/random/thing.md')" "$PROJ"
run_exit "orch-write: still blocks in-root .env with root set"                  2 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/repo/.env')" "$PROJ"
run_exit "orch-write: still allows in-root docs/SRS.md with root set"           0 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/repo/docs/SRS.md')" "$PROJ"

# Relative paths are project-relative by construction — never treated as outside.
run_exit "orch-write: relative docs/SRS.md unaffected by root set"              0 "$ORCH_WRITE_GUARD" "$(w 'docs/SRS.md')" "$PROJ"
run_exit "orch-write: relative .env still blocked with root set"                2 "$ORCH_WRITE_GUARD" "$(w '.env')" "$PROJ"

# Edit tool takes the same path as Write.
run_exit "orch-write: Edit outside root allowed"                               0 "$ORCH_WRITE_GUARD" "$(e '/Users/viet/.config/claude/projects/repo/memory/MEMORY.md')" "$PROJ"

# ISSUE-237: §9 Step 4.6 keeps the TL in the main cwd, so its proposal tree's
# documented default home is <root>/plan-proposal/ — which no row owned, so every
# TL write needed an escape hatch. Root-anchored: a nested copy is NOT claimed.
run_exit "orch-write: allows root plan-proposal/ (relative, ISSUE-237)"          0 "$ORCH_WRITE_GUARD" "$(w 'plan-proposal/phase-54-x/phase.md')"
run_exit "orch-write: allows root plan-proposal/ (absolute under root)"          0 "$ORCH_WRITE_GUARD" "$(w '/Users/viet/repo/plan-proposal/master-plan.md')" "$PROJ"
run_exit "orch-write: does NOT claim a nested docs/x/plan-proposal/"            2 "$ORCH_WRITE_GUARD" "$(w 'notes/x/plan-proposal/master-plan.md')"
run_exit "orch-write: worktree plan-proposal/ still allowed"                    0 "$ORCH_WRITE_GUARD" "$(w '.worktrees/tl-T-001/plan-proposal/master-plan.md')"

# === Sub-agent context (path inside .worktrees/) — always allow ===
run_exit "orch-write: allows .worktrees/ba-T-001/docs/SRS.md"      0 "$ORCH_WRITE_GUARD" "$(w '.worktrees/ba-T-001/docs/SRS.md')"
run_exit "orch-write: allows .worktrees/sa-T-002/docs/architecture.md" 0 "$ORCH_WRITE_GUARD" "$(w '.worktrees/sa-T-002/docs/architecture.md')"
run_exit "orch-write: allows .worktrees/be-dev-T-003/package.json" 0 "$ORCH_WRITE_GUARD" "$(w '.worktrees/be-dev-T-003/package.json')"
run_exit "orch-write: allows .worktrees/devops-T-004/Dockerfile"   0 "$ORCH_WRITE_GUARD" "$(w '.worktrees/devops-T-004/Dockerfile')"

# === Escape hatch ===
run_exit "orch-write: escape hatch allows docs/SRS.md write"  0 "$ORCH_WRITE_GUARD" "$(w 'docs/SRS.md')" "CLAUDE_ALLOW_ORCHESTRATOR_WRITE=1"
run_exit "orch-write: escape hatch allows package.json"       0 "$ORCH_WRITE_GUARD" "$(w 'package.json')" "CLAUDE_ALLOW_ORCHESTRATOR_WRITE=1"

# === Logical-ownership-first model (v0.3.2) — role-owned docs allow from any cwd ===
# These verify the fix to the cwd-detection problem (sub-agents now write directly
# to their owned paths without physical worktree isolation).
run_exit "orch-write: allows docs/uiux/refs/T-168.md (FE Dev-owned)"           0 "$ORCH_WRITE_GUARD" "$(w 'docs/uiux/refs/T-168.md')"
run_exit "orch-write: allows docs/uiux/visual-specs/T-168.md (QA-Author)"      0 "$ORCH_WRITE_GUARD" "$(w 'docs/uiux/visual-specs/T-168.md')"
run_exit "orch-write: allows docs/uiux/completeness-reports/T-168.md (BA)"     0 "$ORCH_WRITE_GUARD" "$(w 'docs/uiux/completeness-reports/T-168.md')"
run_exit "orch-write: allows docs/uiux/post-implementation-reports/T-168.md"   0 "$ORCH_WRITE_GUARD" "$(w 'docs/uiux/post-implementation-reports/T-168.md')"
run_exit "orch-write: allows docs/uiux/figma-mappings/v29.md (Designer)"       0 "$ORCH_WRITE_GUARD" "$(w 'docs/uiux/figma-mappings/v29.md')"
run_exit "orch-write: allows docs/test-cases/by-task/T-168/api.md"             0 "$ORCH_WRITE_GUARD" "$(w 'docs/test-cases/by-task/T-168/api.md')"
# The executable half of the same case packs. Without these rows the spec trees resolved
# to null ownership and were refused as `unrecognized-path`, so the pack landed and the
# spec did not.
run_exit "orch-write: allows integration_test/by_us/ spec (QA-Author)"        0 "$ORCH_WRITE_GUARD" "$(w 'integration_test/by_us/us_002_plan_adopt_test.dart')"
run_exit "orch-write: allows integration_test/by_task/ spec (QA-Author)"      0 "$ORCH_WRITE_GUARD" "$(w 'integration_test/by_task/T_144/api_test.dart')"
run_exit "orch-write: allows e2e/specs/by-us/ spec (QA-Author, Playwright)"   0 "$ORCH_WRITE_GUARD" "$(w 'frontend/admin-web/e2e/specs/by-us/us-044.spec.ts')"
run_exit "orch-write: allows e2e/specs/by-task/ spec (QA-Author, Playwright)" 0 "$ORCH_WRITE_GUARD" "$(w 'frontend/admin-web/e2e/specs/by-task/T-248.spec.ts')"
# Scoped to the per-mode pack directories, NOT to the whole spec tree: helpers, fixtures,
# pages, goldens and app-bootstrap tests are shared across modes and owned by nobody, so
# they must still force operator classification.
run_exit "orch-write: blocks integration_test/helpers/ (shared, unowned)"     2 "$ORCH_WRITE_GUARD" "$(w 'integration_test/helpers/shared.dart')"
run_exit "orch-write: blocks integration_test app-boot test (unowned)"        2 "$ORCH_WRITE_GUARD" "$(w 'integration_test/app_boot_test.dart')"
run_exit "orch-write: blocks non-pack e2e spec (unowned)"                     2 "$ORCH_WRITE_GUARD" "$(w 'frontend/admin-web/e2e/specs/smoke.spec.ts')"
# The separator trap, pinned in both directions: the Flutter tree is by_us/by_task
# (UNDERSCORE) and the Playwright tree is by-us/by-task (HYPHEN). A row written with the
# wrong separator silently never matches, which is how a whole tree goes unowned without
# anything failing. Each spelling must match ONLY its own tree.
run_exit "orch-write: blocks hyphen by-us in the Flutter tree"                2 "$ORCH_WRITE_GUARD" "$(w 'integration_test/by-us/x.dart')"
run_exit "orch-write: blocks underscore by_us in the Playwright tree"         2 "$ORCH_WRITE_GUARD" "$(w 'frontend/admin-web/e2e/specs/by_us/x.spec.ts')"
run_exit "orch-write: allows docs/srs-diffs/v29-to-v30.md (BA iteration)"      0 "$ORCH_WRITE_GUARD" "$(w 'docs/srs-diffs/v29-to-v30.md')"
run_exit "orch-write: allows docs/brownfield-confirmation/auth.md (BA Mode E)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/brownfield-confirmation/auth.md')"
run_exit "orch-write: allows docs/oq-resolutions/OQ-005.md (OQ Resolver)"      0 "$ORCH_WRITE_GUARD" "$(w 'docs/oq-resolutions/OQ-005.md')"
run_exit "orch-write: allows docs/archaeology-reports/auth.md (Archaeologist)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/archaeology-reports/auth.md')"

# srs-validator additions (v0.3.3 — two-step sign-off + conversational additions)
run_exit "orch-write: allows docs/srs-validation-reports/v1.0.md (srs-source-validator, first gate)"   0 "$ORCH_WRITE_GUARD" "$(w 'docs/srs-validation-reports/v1.0.md')"
run_exit "orch-write: allows docs/srs-feasibility-reports/v1.0.md (srs-feasibility-validator, second gate)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/srs-feasibility-reports/v1.0.md')"
run_exit "orch-write: allows docs/requirements/conversational-additions/X.md (BA)"  0 "$ORCH_WRITE_GUARD" "$(w 'docs/requirements/conversational-additions/2026-06-04-add-batch-rbac.md')"
run_exit "orch-write: allows docs/requirements/design-extracted/X.md (UI/UX Designer extract)" 0 "$ORCH_WRITE_GUARD" "$(w 'docs/requirements/design-extracted/abc123-2026-06-04.md')"
run_exit "orch-write: allows docs/requirements/initial-prd.md (upstream-input)"     0 "$ORCH_WRITE_GUARD" "$(w 'docs/requirements/initial-prd.md')"

# === Orchestrator-only paths still allowed only by Orchestrator (existing semantic) ===
run_exit "orch-write: allows docs/plan/master-plan.md (Orchestrator)"          0 "$ORCH_WRITE_GUARD" "$(w 'docs/plan/master-plan.md')"
run_exit "orch-write: allows docs/iteration-plan/v30.md (Orchestrator)"        0 "$ORCH_WRITE_GUARD" "$(w 'docs/iteration-plan/v30.md')"
run_exit "orch-write: allows docs/open-issues.md (shared)"                     0 "$ORCH_WRITE_GUARD" "$(w 'docs/open-issues.md')"

# === Unknown-doc paths under docs/ still BLOCK (force operator classification) ===
run_exit "orch-write: blocks docs/randomthing.md (unknown-doc)"                2 "$ORCH_WRITE_GUARD" "$(w 'docs/randomthing.md')"
run_exit "orch-write: blocks docs/subdir/foo.md (unknown-doc)"                 2 "$ORCH_WRITE_GUARD" "$(w 'docs/subdir/foo.md')"

# === Unknown paths anywhere still BLOCK ===
run_exit "orch-write: blocks root-level random.txt"                            2 "$ORCH_WRITE_GUARD" "$(w 'random.txt')"
run_exit "orch-write: blocks scripts/migrate.sh (no role ownership declared)"  2 "$ORCH_WRITE_GUARD" "$(w 'scripts/migrate.sh')"

# === Operator-only (.env family) always blocks even from main cwd ===
run_exit "orch-write: blocks .env.local"                                       2 "$ORCH_WRITE_GUARD" "$(w '.env.local')"
run_exit "orch-write: blocks .env.production"                                  2 "$ORCH_WRITE_GUARD" "$(w '.env.production')"

# === Non-trigger ===
run_exit "orch-write: ignores Read tool"                      0 "$ORCH_WRITE_GUARD" '{"tool_name":"Read","tool_input":{"file_path":"docs/SRS.md"}}'
run_exit "orch-write: ignores Bash tool"                      0 "$ORCH_WRITE_GUARD" '{"tool_name":"Bash","tool_input":{"command":"echo > docs/SRS.md"}}'
run_exit "orch-write: ignores empty stdin"                    0 "$ORCH_WRITE_GUARD" ''
run_exit "orch-write: ignores malformed JSON"                 0 "$ORCH_WRITE_GUARD" 'not json'

# ---------------- orchestrator-bash-guard.cjs ----------------
echo
echo "orchestrator-bash-guard.cjs:"

# Helper: build Bash event with cwd field.
bc() {
  # bc <command> [cwd]
  local cmd="$1"
  local cwd="${2:-/repo}"
  printf '{"tool_name":"Bash","tool_input":{"command":%s},"cwd":"%s"}' "$(printf '%s' "$cmd" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read()))')" "$cwd"
}

# === Read-only / inspection — allow (cwd = main repo) ===
run_exit "orch-bash: allows ls"                  0 "$ORCH_BASH_GUARD" "$(bc 'ls -la docs/')"
run_exit "orch-bash: allows grep"                0 "$ORCH_BASH_GUARD" "$(bc 'grep -r foo docs/')"
run_exit "orch-bash: allows find"                0 "$ORCH_BASH_GUARD" "$(bc 'find . -name *.md')"
run_exit "orch-bash: allows cat"                 0 "$ORCH_BASH_GUARD" "$(bc 'cat docs/SRS.md')"
run_exit "orch-bash: allows git status"          0 "$ORCH_BASH_GUARD" "$(bc 'git status -s')"
run_exit "orch-bash: allows git log"             0 "$ORCH_BASH_GUARD" "$(bc 'git log --oneline -10')"
run_exit "orch-bash: allows git diff"            0 "$ORCH_BASH_GUARD" "$(bc 'git diff HEAD')"
run_exit "orch-bash: allows git commit"          0 "$ORCH_BASH_GUARD" "$(bc 'git commit -m feat:plan-update')"
run_exit "orch-bash: allows git add"             0 "$ORCH_BASH_GUARD" "$(bc 'git add docs/plan/')"
run_exit "orch-bash: allows git init"            0 "$ORCH_BASH_GUARD" "$(bc 'git init --initial-branch=main')"
run_exit "orch-bash: allows git worktree add"    0 "$ORCH_BASH_GUARD" "$(bc 'git worktree add .worktrees/be-dev-T-001 main')"
run_exit "orch-bash: allows docker ps"           0 "$ORCH_BASH_GUARD" "$(bc 'docker ps -a')"
run_exit "orch-bash: allows docker inspect"      0 "$ORCH_BASH_GUARD" "$(bc 'docker inspect statoverflow-api-1')"
run_exit "orch-bash: allows docker logs"         0 "$ORCH_BASH_GUARD" "$(bc 'docker logs statoverflow-api-1')"
run_exit "orch-bash: allows node -c (syntax)"    0 "$ORCH_BASH_GUARD" "$(bc 'node -c .claude/hooks/foo.cjs')"

# === Mutating — block (cwd = main repo) ===
run_exit "orch-bash: blocks npm install"          2 "$ORCH_BASH_GUARD" "$(bc 'npm install lodash')"
run_exit "orch-bash: blocks pip install"          2 "$ORCH_BASH_GUARD" "$(bc 'pip install requests')"
run_exit "orch-bash: blocks pnpm add"             2 "$ORCH_BASH_GUARD" "$(bc 'pnpm add react')"
run_exit "orch-bash: blocks cargo add"            2 "$ORCH_BASH_GUARD" "$(bc 'cargo add tokio')"
run_exit "orch-bash: blocks docker compose up"    2 "$ORCH_BASH_GUARD" "$(bc 'docker compose up -d --wait')"
run_exit "orch-bash: blocks docker compose down"  2 "$ORCH_BASH_GUARD" "$(bc 'docker compose down -v')"
run_exit "orch-bash: blocks docker run"           2 "$ORCH_BASH_GUARD" "$(bc 'docker run -d nginx')"
run_exit "orch-bash: blocks docker exec"          2 "$ORCH_BASH_GUARD" "$(bc 'docker exec foo bash')"
run_exit "orch-bash: blocks docker build"         2 "$ORCH_BASH_GUARD" "$(bc 'docker build -t myimg .')"
run_exit "orch-bash: blocks kubectl apply"        2 "$ORCH_BASH_GUARD" "$(bc 'kubectl apply -f deploy.yaml')"
PSQL_INSERT_PAYLOAD=$(python3 -c 'import json; print(json.dumps({"tool_name":"Bash","tool_input":{"command":"psql -c \"INSERT INTO users VALUES (1)\""},"cwd":"/repo"}))')
run_exit "orch-bash: blocks psql INSERT"          2 "$ORCH_BASH_GUARD" "$PSQL_INSERT_PAYLOAD"
run_exit "orch-bash: blocks psql -f script"       2 "$ORCH_BASH_GUARD" "$(bc 'psql -f migrate.sql')"
run_exit "orch-bash: blocks redis SET"            2 "$ORCH_BASH_GUARD" "$(bc 'redis-cli SET foo bar')"
run_exit "orch-bash: blocks curl -X POST"         2 "$ORCH_BASH_GUARD" "$(bc 'curl -X POST http://localhost:3000/api/u')"
run_exit "orch-bash: blocks curl --data"          2 "$ORCH_BASH_GUARD" "$(bc 'curl --data name=foo http://localhost:3000/api')"
run_exit "orch-bash: blocks wget --post-data"     2 "$ORCH_BASH_GUARD" "$(bc 'wget --post-data=x http://localhost:3000')"
run_exit "orch-bash: blocks rm -rf"               2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf docs/old/')"
run_exit "orch-bash: blocks rm -f"                2 "$ORCH_BASH_GUARD" "$(bc 'rm -f docs/old.md')"
run_exit "orch-bash: blocks rmdir outside cleanup surface" 2 "$ORCH_BASH_GUARD" "$(bc 'rmdir docs/old')"
run_exit "orch-bash: blocks mv"                   2 "$ORCH_BASH_GUARD" "$(bc 'mv docs/old.md docs/new.md')"
run_exit "orch-bash: blocks sed -i"               2 "$ORCH_BASH_GUARD" "$(bc 'sed -i s/foo/bar/g src/api/handler.ts')"
run_exit "orch-bash: blocks perl -i"              2 "$ORCH_BASH_GUARD" "$(bc 'perl -i.bak -pe s/foo/bar/ src/foo.ts')"
run_exit "orch-bash: blocks redirect to src"      2 "$ORCH_BASH_GUARD" "$(bc 'echo \"export default function\" > src/foo.ts')"
run_exit "orch-bash: blocks redirect to docs/SRS" 2 "$ORCH_BASH_GUARD" "$(bc 'echo \"# SRS\" > docs/SRS.md')"
run_exit "orch-bash: blocks redirect to .env"     2 "$ORCH_BASH_GUARD" "$(bc 'echo KEY=val > .env')"
run_exit "orch-bash: blocks tee to package.json"  2 "$ORCH_BASH_GUARD" "$(bc 'cat config | tee package.json')"
run_exit "orch-bash: blocks git push"             2 "$ORCH_BASH_GUARD" "$(bc 'git push origin main')"
run_exit "orch-bash: blocks git pull"             2 "$ORCH_BASH_GUARD" "$(bc 'git pull origin main')"
run_exit "orch-bash: blocks git merge"            2 "$ORCH_BASH_GUARD" "$(bc 'git merge feature/x')"
run_exit "orch-bash: blocks git cherry-pick"      2 "$ORCH_BASH_GUARD" "$(bc 'git cherry-pick abc1234')"
run_exit "orch-bash: blocks git reset --hard"     2 "$ORCH_BASH_GUARD" "$(bc 'git reset --hard HEAD~1')"
run_exit "orch-bash: blocks git rebase"           2 "$ORCH_BASH_GUARD" "$(bc 'git rebase main')"
run_exit "orch-bash: blocks git rebase -i"        2 "$ORCH_BASH_GUARD" "$(bc 'git rebase -i HEAD~3')"
run_exit "orch-bash: blocks git checkout --"      2 "$ORCH_BASH_GUARD" "$(bc 'git checkout -- src/foo.ts')"
run_exit "orch-bash: blocks git clean -fd"        2 "$ORCH_BASH_GUARD" "$(bc 'git clean -fd')"
run_exit "orch-bash: blocks chmod"                2 "$ORCH_BASH_GUARD" "$(bc 'chmod +x deploy.sh')"
run_exit "orch-bash: blocks chown"                2 "$ORCH_BASH_GUARD" "$(bc 'chown viet:viet docs/')"
run_exit "orch-bash: blocks npm run build"        2 "$ORCH_BASH_GUARD" "$(bc 'npm run build')"
run_exit "orch-bash: blocks cargo build"          2 "$ORCH_BASH_GUARD" "$(bc 'cargo build --release')"
run_exit "orch-bash: blocks go build"             2 "$ORCH_BASH_GUARD" "$(bc 'go build ./...')"
run_exit "orch-bash: blocks make"                 2 "$ORCH_BASH_GUARD" "$(bc 'make all')"
run_exit "orch-bash: blocks systemctl restart"    2 "$ORCH_BASH_GUARD" "$(bc 'systemctl restart nginx')"
run_exit "orch-bash: blocks docker system prune"  2 "$ORCH_BASH_GUARD" "$(bc 'docker system prune -af')"

# === Orchestrator transient cleanup carve-out ===
run_exit "orch-bash: allows rm logical-role handoff dir" 0 "$ORCH_BASH_GUARD" "$(bc 'rm -rf -- .worktrees/ba-T-001')"
run_exit "orch-bash: allows rmdir logical-role handoff dir" 0 "$ORCH_BASH_GUARD" "$(bc 'rmdir .worktrees/sa-T-002')"
run_exit "orch-bash: allows rm dispatch journal" 0 "$ORCH_BASH_GUARD" "$(bc 'rm -- .claude/dispatch-journal/ba-T-001.json')"
run_exit "orch-bash: allows cleanup globs" 0 "$ORCH_BASH_GUARD" "$(bc 'rm -rf .worktrees/ba-* .claude/dispatch-journal/*.json')"
run_exit "orch-bash: allows absolute cleanup target" 0 "$ORCH_BASH_GUARD" "$(bc 'rm -rf /repo/.worktrees/tl-T-003')"
run_exit "orch-bash: allows quoted cleanup target" 0 "$ORCH_BASH_GUARD" "$(bc 'rm -rf ".worktrees/role task"')"
run_exit "orch-bash: blocks cleanup-root removal" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf .worktrees')"
run_exit "orch-bash: blocks journal-root removal" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf .claude/dispatch-journal')"
run_exit "orch-bash: blocks mixed cleanup and project targets" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf .worktrees/ba-T-001 docs/old')"
run_exit "orch-bash: blocks cleanup traversal escape" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf .worktrees/../docs')"
run_exit "orch-bash: blocks composed cleanup command" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf .worktrees/ba-T-001 && rm -rf docs')"
# ISSUE-237(2): the ingested root proposal tree must be discardable at Step 7.
# The tree itself is removable (it is the transient artifact); nothing beside it.
run_exit "orch-bash: allows rm -rf of the root plan-proposal tree" 0 "$ORCH_BASH_GUARD" "$(bc 'rm -rf plan-proposal')"
run_exit "orch-bash: allows rm -rf plan-proposal/ (trailing slash)" 0 "$ORCH_BASH_GUARD" "$(bc 'rm -rf plan-proposal/')"
run_exit "orch-bash: allows rm inside the plan-proposal tree" 0 "$ORCH_BASH_GUARD" "$(bc 'rm plan-proposal/phase-54-x/phase.md')"
run_exit "orch-bash: blocks a nested docs/plan-proposal"  2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf docs/plan-proposal')"
run_exit "orch-bash: blocks plan-proposal traversal escape" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf plan-proposal/../docs')"
# §9 Step 0.5 root plan-update stragglers: the rule prescribed an
# rm this guard refused in every spelling, so the pre-flight step could never run.
run_exit "orch-bash: allows Step 0.5 rm plan-update*.json (as written)" 0 "$ORCH_BASH_GUARD" "$(bc 'rm plan-update*.json')"
run_exit "orch-bash: allows rm -f plan-update.json at root"            0 "$ORCH_BASH_GUARD" "$(bc 'rm -f plan-update.json')"
run_exit "orch-bash: allows rm of named root stragglers"               0 "$ORCH_BASH_GUARD" "$(bc 'rm plan-update.json plan-update-T-005.json')"
run_exit "orch-bash: allows \$CLAUDE_PROJECT_DIR straggler spelling"   0 "$ORCH_BASH_GUARD" "$(bc 'rm $CLAUDE_PROJECT_DIR/plan-update.json')"
run_exit "orch-bash: blocks a nested docs/plan-update.json"            2 "$ORCH_BASH_GUARD" "$(bc 'rm docs/plan-update.json')"
run_exit "orch-bash: blocks a straggler mixed with a non-cleanup path" 2 "$ORCH_BASH_GUARD" "$(bc 'rm plan-update.json docs/SRS.md')"
run_exit "orch-bash: blocks a non-json plan-update name"               2 "$ORCH_BASH_GUARD" "$(bc 'rm plan-update.json.bak')"
run_exit "orch-bash: blocks a composed straggler rm"                   2 "$ORCH_BASH_GUARD" "$(bc 'rm plan-update.json && rm docs/SRS.md')"
run_exit "orch-bash: blocks rmdir on a straggler name"                 2 "$ORCH_BASH_GUARD" "$(bc 'rmdir plan-update.json')"
run_exit "orch-bash: blocks a glob above the straggler segment"        2 "$ORCH_BASH_GUARD" "$(bc 'rm */plan-update.json')"
run_exit "orch-bash: blocks plan-proposal mixed with docs" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf plan-proposal docs/plan')"

# === ISSUE-213/214/219/224: the carve-out must accept the spellings the
# === Orchestrator rules themselves write, and must name its real disqualifier.
# The §9 Step 7f cleanup was blocked in a live run because the command used a
# $CLAUDE_PROJECT_DIR-rooted path; the guard refused every operand containing '$'
# and then reported "rm without protective flags — sub-agent territory", which
# describes neither the cause nor a usable remedy. Guards must not hard-code a
# path spelling upstream owns, and must name the real cause (ISSUE-179 rule).
run_exit "orch-bash: allows \$CLAUDE_PROJECT_DIR-rooted journal removal" 0 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -f $CLAUDE_PROJECT_DIR/.claude/dispatch-journal/fe-dev-T-246.json')" "CLAUDE_PROJECT_DIR=/repo"
run_exit "orch-bash: allows \${CLAUDE_PROJECT_DIR}-rooted journal removal" 0 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -f ${CLAUDE_PROJECT_DIR}/.claude/dispatch-journal/fe-dev-T-246.json')" "CLAUDE_PROJECT_DIR=/repo"
run_exit "orch-bash: allows \$CLAUDE_PROJECT_DIR-rooted worktree removal" 0 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf $CLAUDE_PROJECT_DIR/.worktrees/fe-dev-T-246')" "CLAUDE_PROJECT_DIR=/repo"
run_exit "orch-bash: allows \$PWD-rooted journal removal" 0 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -f $PWD/.claude/dispatch-journal/fe-dev-T-246.json')"
run_exit "orch-bash: allows bare rm of a journal entry" 0 "$ORCH_BASH_GUARD" \
  "$(bc 'rm .claude/dispatch-journal/fe-dev-T-246.json')"

# Expansion is an allowlist, not a general substitution: anything it cannot
# resolve stays refused, so the descendant proof is never bypassed.
run_exit "orch-bash: blocks \$HOME-rooted removal" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -f $HOME/.ssh/id_rsa')"
run_exit "orch-bash: blocks unknown variable in cleanup target" 2 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf $SOME_DIR/.worktrees/ba-T-001')"
run_exit "orch-bash: blocks command substitution in cleanup target" 2 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -f $(cat /tmp/target)')"
run_exit "orch-bash: blocks \$CLAUDE_PROJECT_DIR escape above cleanup roots" 2 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf $CLAUDE_PROJECT_DIR/src')" "CLAUDE_PROJECT_DIR=/repo"
run_exit "orch-bash: blocks rmdir -p above a cleanup root" 2 "$ORCH_BASH_GUARD" \
  "$(bc 'rmdir -p .worktrees/fe-dev-T-246')"

# The refusal message must name the actual disqualifier, and must NOT reuse the
# generic "sub-agent territory" text that sent an author re-scoping correct work.
run_stderr_contains "orch-bash: refusal names unexpanded-variable" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf $SOME_DIR/.worktrees/ba-T-001')" "Disqualifier (unexpanded-variable)"
run_stderr_contains "orch-bash: refusal names composition" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf .worktrees/ba-T-001 && rm -rf docs')" "Disqualifier (composition)"
run_stderr_contains "orch-bash: refusal names outside-cleanup-roots" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf .worktrees')" "Disqualifier (outside-cleanup-roots)"
run_stderr_contains "orch-bash: refusal names rmdir-parents" "$ORCH_BASH_GUARD" \
  "$(bc 'rmdir -p .worktrees/fe-dev-T-246')" "Disqualifier (rmdir-parents)"
run_stderr_contains "orch-bash: refusal quotes the canonical Step 7f form" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf .worktrees')" "rm .claude/dispatch-journal/<role>-<task-id>.json"
run_stderr_lacks "orch-bash: cleanup refusal avoids the generic sub-agent text" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf .worktrees')" "sub-agent territory"
run_stderr_lacks "orch-bash: cleanup refusal does not advertise the env escape hatch as a remedy" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf .worktrees')" "Escape hatch (rare"
# A removal that names no cleanup surface is not an attempted carve-out use and keeps
# the original generic guidance, so ordinary mis-scoped work is still explained correctly.
run_stderr_contains "orch-bash: non-cleanup rm keeps generic guidance" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf docs/old/')" "sub-agent territory"
run_stderr_contains "orch-bash: \$HOME removal keeps generic guidance" "$ORCH_BASH_GUARD" \
  "$(bc 'rm -f $HOME/.ssh/id_rsa')" "sub-agent territory"
run_exit "orch-bash: blocks variable cleanup target" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf $TARGET')"
run_exit "orch-bash: blocks cleanup command substitution" 2 "$ORCH_BASH_GUARD" "$(bc 'rm -rf \".worktrees/`printf bad`\"')"
run_exit "orch-bash: blocks rmdir parents mode" 2 "$ORCH_BASH_GUARD" "$(bc 'rmdir -p .worktrees/ba-T-001/nested')"
CLEANUP_GUARD_ROOT="$FIX_ROOT/orch-cleanup"
mkdir -p "$CLEANUP_GUARD_ROOT/.worktrees" "$CLEANUP_GUARD_ROOT/outside/child"
ln -s "$CLEANUP_GUARD_ROOT/outside" "$CLEANUP_GUARD_ROOT/.worktrees/link"
run_exit "orch-bash: blocks cleanup through symlink" 2 "$ORCH_BASH_GUARD" \
  "$(bc 'rm -rf .worktrees/link/child' "$CLEANUP_GUARD_ROOT")" "CLAUDE_PROJECT_DIR=$CLEANUP_GUARD_ROOT"

# === Sub-agent context (cwd inside .worktrees/) — all allow ===
run_exit "orch-bash: sub-agent allows npm install"     0 "$ORCH_BASH_GUARD" "$(bc 'npm install lodash' '/repo/.worktrees/be-dev-T-001')"
run_exit "orch-bash: sub-agent allows docker compose"  0 "$ORCH_BASH_GUARD" "$(bc 'docker compose up -d' '/repo/.worktrees/devops-T-002')"
run_exit "orch-bash: sub-agent allows sed -i"          0 "$ORCH_BASH_GUARD" "$(bc 'sed -i s/foo/bar/ src/foo.ts' '/repo/.worktrees/be-dev-T-003')"
run_exit "orch-bash: sub-agent defers git push to local-worktree guard" 0 "$ORCH_BASH_GUARD" "$(bc 'git push origin feature' '/repo/.worktrees/be-dev-T-004')"
run_exit "orch-bash: sub-agent allows redirect to src" 0 "$ORCH_BASH_GUARD" "$(bc 'echo x > src/foo.ts' '/repo/.worktrees/be-dev-T-001')"
run_exit "orch-bash: deep nested worktree path"        0 "$ORCH_BASH_GUARD" "$(bc 'npm install' '/repo/.worktrees/be-dev-T-001/server')"

# === Command-scoped worktree (cwd = root) — allow ===
run_exit "orch-bash: cd worktree && build allowed"     0 "$ORCH_BASH_GUARD" "$(bc 'cd .worktrees/fe-dev-T-042 && npm run build')"
run_exit "orch-bash: cd abs worktree && install"       0 "$ORCH_BASH_GUARD" "$(bc 'cd /repo/.worktrees/be-dev-T-001/server && npm install')"
run_exit "orch-bash: git -C worktree push deferred"    0 "$ORCH_BASH_GUARD" "$(bc 'git -C .worktrees/be-dev-T-001 push origin feat')"
run_exit "orch-bash: make -C worktree allowed"         0 "$ORCH_BASH_GUARD" "$(bc 'make -C .worktrees/be-dev-T-001 build')"
run_exit "orch-bash: --prefix worktree allowed"        0 "$ORCH_BASH_GUARD" "$(bc 'npm --prefix .worktrees/fe-dev-T-001 run build')"
run_exit "orch-bash: pushd worktree allowed"           0 "$ORCH_BASH_GUARD" "$(bc 'pushd .worktrees/be-dev-T-001 && cargo build')"

# === Non-worktree scope must still block (cwd = root) ===
run_exit "orch-bash: cd src && build still blocked"    2 "$ORCH_BASH_GUARD" "$(bc 'cd src && npm run build')"
run_exit "orch-bash: worktree mention is not scope"    2 "$ORCH_BASH_GUARD" "$(bc 'echo .worktrees/foo > src/x.ts')"

# === Escape hatch ===
run_exit "orch-bash: escape hatch allows npm install"  0 "$ORCH_BASH_GUARD" "$(bc 'npm install lodash')" "CLAUDE_ALLOW_ORCHESTRATOR_BASH=1"
run_exit "orch-bash: escape hatch allows docker compose" 0 "$ORCH_BASH_GUARD" "$(bc 'docker compose up')" "CLAUDE_ALLOW_ORCHESTRATOR_BASH=1"

# === Non-trigger ===
run_exit "orch-bash: ignores non-Bash tool (Write)"    0 "$ORCH_BASH_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"src/foo.ts","content":"x"}}'
run_exit "orch-bash: ignores empty stdin"              0 "$ORCH_BASH_GUARD" ''
run_exit "orch-bash: ignores malformed JSON"           0 "$ORCH_BASH_GUARD" 'not json'

# ---------------- local-worktree-git-guard.cjs ----------------
echo
echo "local-worktree-git-guard.cjs:"

run_exit "local-git: allows detached worktree add"      0 "$LOCAL_GIT_GUARD" "$(bc 'git worktree add --detach .worktrees/be-dev-T-001 HEAD')"
run_exit "local-git: blocks branch-backed agent worktree add" 2 "$LOCAL_GIT_GUARD" "$(bc 'git worktree add -b agent/be-dev/T-001 .worktrees/be-dev-T-001 HEAD')"
run_exit "local-git: blocks branch-backed .worktrees add" 2 "$LOCAL_GIT_GUARD" "$(bc 'git worktree add -b feature/be-dev-T-001 .worktrees/be-dev-T-001 HEAD')"
run_exit "local-git: blocks reset branch-backed .worktrees add" 2 "$LOCAL_GIT_GUARD" "$(bc 'git worktree add -B feature/be-dev-T-001 .worktrees/be-dev-T-001 HEAD')"
run_exit "local-git: blocks --branch agent worktree add" 2 "$LOCAL_GIT_GUARD" "$(bc 'git worktree add --branch agent/fe-dev/T-002 .worktrees/fe-dev-T-002 HEAD')"
run_exit "local-git: allows normal git status in worktree" 0 "$LOCAL_GIT_GUARD" "$(bc 'git status -s' '/repo/.worktrees/be-dev-T-001')"
run_exit "local-git: allows local commit in worktree"  0 "$LOCAL_GIT_GUARD" "$(bc 'git commit -m \"feat(api): add endpoint\"' '/repo/.worktrees/be-dev-T-001')"
run_exit "local-git: blocks push from worktree cwd"    2 "$LOCAL_GIT_GUARD" "$(bc 'git push origin HEAD' '/repo/.worktrees/be-dev-T-001')"
run_exit "local-git: blocks pull from worktree cwd"    2 "$LOCAL_GIT_GUARD" "$(bc 'git pull origin main' '/repo/.worktrees/be-dev-T-001')"
run_exit "local-git: blocks merge in worktree cwd"     2 "$LOCAL_GIT_GUARD" "$(bc 'git merge main' '/repo/.worktrees/be-dev-T-001')"
run_exit "local-git: blocks rebase in worktree cwd"    2 "$LOCAL_GIT_GUARD" "$(bc 'git rebase main' '/repo/.worktrees/be-dev-T-001')"
run_exit "local-git: blocks cherry-pick in worktree cwd" 2 "$LOCAL_GIT_GUARD" "$(bc 'git cherry-pick abc1234' '/repo/.worktrees/be-dev-T-001')"
run_exit "local-git: blocks git -C worktree push"      2 "$LOCAL_GIT_GUARD" "$(bc 'git -C .worktrees/be-dev-T-001 push origin HEAD')"
run_exit "local-git: blocks git -C worktree merge"     2 "$LOCAL_GIT_GUARD" "$(bc 'git -C .worktrees/be-dev-T-001 merge main')"
run_exit "local-git: blocks cd worktree then push"     2 "$LOCAL_GIT_GUARD" "$(bc 'cd .worktrees/fe-dev-T-042 && git push origin HEAD')"
run_exit "local-git: blocks push of agent branch from root" 2 "$LOCAL_GIT_GUARD" "$(bc 'git push origin agent/be-dev/T-001')"
run_exit "local-git: blocks merge of agent branch from root" 2 "$LOCAL_GIT_GUARD" "$(bc 'git merge agent/be-dev/T-001')"
run_exit "local-git: allows push of non-agent branch from root (orchestrator guard handles root pushes)" 0 "$LOCAL_GIT_GUARD" "$(bc 'git push origin feature/foo')"
run_exit "local-git: escape hatch allows blocked command" 0 "$LOCAL_GIT_GUARD" "$(bc 'git push origin HEAD' '/repo/.worktrees/be-dev-T-001')" "CLAUDE_ALLOW_LOCAL_WORKTREE_GIT=1"
run_exit "local-git: ignores non-Bash tool"             0 "$LOCAL_GIT_GUARD" '{"tool_name":"Write","tool_input":{"file_path":"x","content":"x"}}'
run_exit "local-git: ignores empty stdin"               0 "$LOCAL_GIT_GUARD" ''
run_exit "local-git: ignores malformed JSON"            0 "$LOCAL_GIT_GUARD" 'not json'

# ---------------- plan-update-location-guard.cjs ----------------
echo
echo "plan-update-location-guard.cjs:"

# Helpers reuse w() / e() from earlier blocks.

# === Block cases (plan-update*.json outside .worktrees/) ===
run_exit "plan-update-loc: blocks plan-update.json at root"            2 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'plan-update.json')"
run_exit "plan-update-loc: blocks plan-update-T-001.json at root"      2 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'plan-update-T-001.json')"
run_exit "plan-update-loc: blocks plan-update-2026-05-31.json at root" 2 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'plan-update-2026-05-31.json')"
run_exit "plan-update-loc: blocks Edit on root plan-update.json"        2 "$PLAN_UPDATE_LOCATION_GUARD" "$(e 'plan-update.json')"
run_exit "plan-update-loc: blocks absolute root path"                   2 "$PLAN_UPDATE_LOCATION_GUARD" "$(w '/Users/viet/repo/plan-update.json')"
run_exit "plan-update-loc: blocks docs/ subdir"                         2 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'docs/plan-update.json')"

# === Allow cases (inside .worktrees/) ===
run_exit "plan-update-loc: allows .worktrees/be-dev-T-001/plan-update.json"  0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w '.worktrees/be-dev-T-001/plan-update.json')"
run_exit "plan-update-loc: allows .worktrees/sa-T-002/plan-update.json"      0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w '.worktrees/sa-T-002/plan-update.json')"
run_exit "plan-update-loc: allows .worktrees/qa-author-T-003/plan-update.json" 0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w '.worktrees/qa-author-T-003/plan-update.json')"
run_exit "plan-update-loc: allows absolute worktree path"                    0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w '/Users/viet/repo/.worktrees/be-dev-T-001/plan-update.json')"

# === Non-plan-update files always allowed ===
run_exit "plan-update-loc: ignores docs/SRS.md"                  0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'docs/SRS.md')"
run_exit "plan-update-loc: ignores package.json"                 0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'package.json')"
run_exit "plan-update-loc: ignores docs/plan/master-plan.md"     0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'docs/plan/master-plan.md')"
run_exit "plan-update-loc: ignores plan-summary.json (different prefix)" 0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'plan-summary.json')"

# === Escape hatch ===
run_exit "plan-update-loc: escape hatch allows root write"       0 "$PLAN_UPDATE_LOCATION_GUARD" "$(w 'plan-update.json')" "CLAUDE_ALLOW_PLAN_UPDATE_ROOT=1"

# === Non-trigger tools ===
run_exit "plan-update-loc: ignores Bash tool"                    0 "$PLAN_UPDATE_LOCATION_GUARD" '{"tool_name":"Bash","tool_input":{"command":"cat plan-update.json"}}'
run_exit "plan-update-loc: ignores Read tool"                    0 "$PLAN_UPDATE_LOCATION_GUARD" '{"tool_name":"Read","tool_input":{"file_path":"plan-update.json"}}'
run_exit "plan-update-loc: ignores empty stdin"                  0 "$PLAN_UPDATE_LOCATION_GUARD" ''
run_exit "plan-update-loc: ignores malformed JSON"               0 "$PLAN_UPDATE_LOCATION_GUARD" 'not json'


# ---------------- fe-dev-design-contract-guard.cjs ----------------
echo
echo "fe-dev-design-contract-guard.cjs:"

FE_GUARD="$HOOKS_DIR/fe-dev-design-contract-guard.cjs"

# Build a fixture project with a Frozen design contract for T-100, no contract for T-200.
FE_FIX="$(mktemp -d)"
mkdir -p "$FE_FIX/.claude" "$FE_FIX/docs/uiux/refs"
cat > "$FE_FIX/docs/uiux/refs/T-100.md" <<'EOF'
# Design contract - T-100

- Status: Frozen
- Figma-File-Version: abc

## Reference Render

| Figma Node ID | Dimensions | SHA-256 |
|---|---|---|
| 1:1 | 1440x900 | abc123 |

## Visual Composition Contract

| Frame | Viewport | Root layout | Layer order |
|---|---|---|---|
| Login | 1440x900 | split | background -> form |

## Asset Export Manifest

| Asset ID | Figma Node ID | Class | Status |
|---|---|---|---|
| AST-001 | 1:3 | background-image | exportable |

## Design Element Manifest

| Manifest ID | Frame / State | Figma Node ID | Role | Visible text / value | Implementation requirement | Test/accessibility hook | Notes |
|---|---|---|---|---|---|---|---|
| DEM-001 | Login / Default | 1:2 | input.field | Email | Render email field | login-email | Static |

## Asset Implementation Trace Matrix

| Asset ID | Source path | Code location | Status |
|---|---|---|---|
| AST-001 | frontend/src/assets/login.webp | Login.tsx | implemented |

## Composition Implementation Trace Matrix

| Composition ID | Surface | Viewport | Code location | Status |
|---|---|---|---|---|
| CMP-001 | Login | 1440x900 | Login.tsx | implemented |

## Implementation Trace Matrix

| Manifest ID | Code location | Selector | Status |
|---|---|---|---|
| DEM-001 | frontend/src/Login.tsx | login-email | implemented |
EOF
printf '%s\n' '# Design contract — T-300' '- Status: Draft' > "$FE_FIX/docs/uiux/refs/T-300.md"
cat > "$FE_FIX/docs/uiux/refs/T-400.md" <<'EOF'
# Design contract - T-400

- Status: Frozen

## Design Element Manifest

| Manifest ID | Role |
|---|---|
| DEM-001 | button.action |

## Implementation Trace Matrix

| Manifest ID | Code location | Status |
|---|---|---|
| DEM-001 | frontend/src/Foo.tsx | implemented |
EOF

fe_w() {
  # $1 = absolute file_path, $2 = cwd
  printf '{"tool_name":"Write","tool_input":{"file_path":"%s","content":"x"},"cwd":"%s"}' "$1" "$2"
}
fe_e() {
  printf '{"tool_name":"Edit","tool_input":{"file_path":"%s","old_string":"a","new_string":"b"},"cwd":"%s"}' "$1" "$2"
}

# === Non-fe-dev contexts always pass ===
run_exit "fe-design: non-fe-dev cwd (Orchestrator) passes" 0 "$FE_GUARD" "$(fe_w "$FE_FIX/web/src/Foo.tsx" "$FE_FIX")"
run_exit "fe-design: be-dev worktree passes"               0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/be-dev-T-100/web/src/Foo.tsx" "$FE_FIX/.worktrees/be-dev-T-100")"

# === FE Dev worktree with Frozen design contract passes ===
run_exit "fe-design: Frozen contract allows .tsx write"    0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-100/web/src/Foo.tsx" "$FE_FIX/.worktrees/fe-dev-T-100")"
run_exit "fe-design: Frozen contract allows e2e spec"      0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-100/e2e/login.spec.ts" "$FE_FIX/.worktrees/fe-dev-T-100")"
run_exit "fe-design: Frozen contract allows Edit"          0 "$FE_GUARD" "$(fe_e "$FE_FIX/.worktrees/fe-dev-T-100/web/src/Foo.tsx" "$FE_FIX/.worktrees/fe-dev-T-100")"

# === FE Dev worktree, no design contract — BLOCK ===
run_exit "fe-design: no contract blocks .tsx write"        2 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-200/web/src/Foo.tsx" "$FE_FIX/.worktrees/fe-dev-T-200")"
run_exit "fe-design: no contract blocks .ts write"         2 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-200/src/lib/util.ts" "$FE_FIX/.worktrees/fe-dev-T-200")"
run_exit "fe-design: no contract blocks .css write"        2 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-200/src/styles/main.css" "$FE_FIX/.worktrees/fe-dev-T-200")"

# === FE Dev worktree, contract exists but Draft — BLOCK ===
run_exit "fe-design: Draft contract blocks write"          2 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-300/web/src/Foo.tsx" "$FE_FIX/.worktrees/fe-dev-T-300")"
run_exit "fe-design: Frozen contract missing visual evidence blocks" 2 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-400/web/src/Foo.tsx" "$FE_FIX/.worktrees/fe-dev-T-400")"

# === FE Dev worktree, writing non-FE-source — ALLOW ===
run_exit "fe-design: docs/ write passes (no contract needed)" 0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-200/docs/uiux/refs/T-200.md" "$FE_FIX/.worktrees/fe-dev-T-200")"
run_exit "fe-design: JSON config passes"                   0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-200/package.json" "$FE_FIX/.worktrees/fe-dev-T-200")"
run_exit "fe-design: .md write passes"                     0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-200/README.md" "$FE_FIX/.worktrees/fe-dev-T-200")"

# === Explicit non-UI declaration in the task header — ALLOW without a contract ===
mkdir -p "$FE_FIX/docs/plan/phase-01/tasks"
fe_task() {  # $1 task id, remaining args = header lines
  local id="$1"; shift
  printf '%s\n' "# $id" '- Phase: phase-01' '- Status: in-progress' "$@" > "$FE_FIX/docs/plan/phase-01/tasks/$id.md"
}
fe_src() { fe_w "$FE_FIX/.worktrees/fe-dev-$1/frontend/src/app/layout.tsx" "$FE_FIX/.worktrees/fe-dev-$1"; }
fe_task T-501 '- Track: fe' '- Linked Surface: N/A — scaffold' '- Design sub-status: N/A — scaffold'
fe_task T-502 '- Track: fe' '- Linked Surface: N/A (build script)'
fe_task T-503 '- Track: fe' '- **Design sub-status:** `n/a` <!-- pure library code -->'
fe_task T-504 '- Track: be+fe' '- Linked Surface: null' '- Design sub-status: (only when track is fe or be+fe with UI surface)'
run_exit "fe-design: both fields 'N/A — scaffold' allow"      0 "$FE_GUARD" "$(fe_src T-501)"
run_exit "fe-design: Linked Surface 'N/A (reason)' allows"    0 "$FE_GUARD" "$(fe_src T-502)"
run_exit "fe-design: bold sub-status n/a + comment allows"    0 "$FE_GUARD" "$(fe_src T-503)"
run_exit "fe-design: explicit null beside an unfilled placeholder allows" 0 "$FE_GUARD" "$(fe_src T-504)"
run_exit "fe-design: non-UI allows with cwd=main root"        0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-501/frontend/src/app/page.tsx" "$FE_FIX")"
run_exit "fe-design: non-UI allows a relative worktree path"  0 "$FE_GUARD" "$(fe_w ".worktrees/fe-dev-T-501/frontend/src/app/page.tsx" "$FE_FIX")"

# === Anything short of an explicit declaration — still BLOCK ===
fe_task T-510 '- Track: fe' '- Linked Surface: Login page' '- Design sub-status: design-confirmed'
fe_task T-511 '- Track: fe' '- Linked Surface: Login page' '- Design sub-status: N/A'
fe_task T-512 '- Track: fe' '- Linked Surface: N/A' '- Design sub-status: design-ready-for-review'
fe_task T-513 '- Track: fe'
fe_task T-514 '- Track: fe' '- Linked Surface: TBD' '- Design sub-status: TBD'
fe_task T-515 '- Track: fe' '- Linked Surface: N/A' '- Design sub-status: TBD'
fe_task T-516 '- Track: fe' '- Design sub-status: (only when track is fe or be+fe with UI surface)'
fe_task T-517 '- Track: fe' '' '## Notes' '- Linked Surface: N/A'
run_exit "fe-design: real UI task without contract blocks"    2 "$FE_GUARD" "$(fe_src T-510)"
run_exit "fe-design: real surface outranks N/A sub-status"    2 "$FE_GUARD" "$(fe_src T-511)"
run_exit "fe-design: real sub-status outranks N/A surface"    2 "$FE_GUARD" "$(fe_src T-512)"
run_exit "fe-design: design fields omitted blocks"            2 "$FE_GUARD" "$(fe_src T-513)"
run_exit "fe-design: TBD is not a non-UI declaration"         2 "$FE_GUARD" "$(fe_src T-514)"
run_exit "fe-design: N/A beside TBD blocks"                   2 "$FE_GUARD" "$(fe_src T-515)"
run_exit "fe-design: unfilled template placeholder blocks"    2 "$FE_GUARD" "$(fe_src T-516)"
run_exit "fe-design: N/A outside the header block blocks"     2 "$FE_GUARD" "$(fe_src T-517)"
# A worktree copy of the task file must not let the dispatched role exempt itself.
mkdir -p "$FE_FIX/.worktrees/fe-dev-T-510/docs/plan/phase-01/tasks"
printf '%s\n' '# T-510' '- Track: fe' '- Linked Surface: N/A' > "$FE_FIX/.worktrees/fe-dev-T-510/docs/plan/phase-01/tasks/T-510.md"
run_exit "fe-design: worktree copy of the task file cannot self-exempt" 2 "$FE_GUARD" "$(fe_src T-510)"
run_stderr_contains "fe-design: block reports the declared surface" "$FE_GUARD" "$(fe_src T-511)" "Linked Surface: Login page"
run_stderr_contains "fe-design: block reports a missing task file"  "$FE_GUARD" "$(fe_src T-200)" "was not found or not readable"

# === Escape hatch ===
run_exit "fe-design: escape hatch allows write"            0 "$FE_GUARD" "$(fe_w "$FE_FIX/.worktrees/fe-dev-T-200/web/src/Foo.tsx" "$FE_FIX/.worktrees/fe-dev-T-200")" "CLAUDE_SKIP_DESIGN_CONTRACT_CHECK=1"

# === Non-trigger tools ===
run_exit "fe-design: Bash tool ignored"                    0 "$FE_GUARD" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
run_exit "fe-design: Read tool ignored"                    0 "$FE_GUARD" '{"tool_name":"Read","tool_input":{"file_path":"x"}}'
run_exit "fe-design: empty stdin ignored"                  0 "$FE_GUARD" ''
run_exit "fe-design: malformed JSON ignored"               0 "$FE_GUARD" 'not json'

rm -rf "$FE_FIX"

# ---------------- ui-task-readiness-guard.cjs ----------------
echo
echo "ui-task-readiness-guard.cjs:"

UI_READY="$HOOKS_DIR/ui-task-readiness-guard.cjs"

# Fixture project: UI task T-168 (no artifacts), UI task T-180 (all artifacts), BE task T-200.
UI_FIX="$(mktemp -d)"
mkdir -p "$UI_FIX/.claude" "$UI_FIX/docs/plan/phase-22/tasks"
printf '%s\n' '# T-168 — Batch UI' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' > "$UI_FIX/docs/plan/phase-22/tasks/T-168.md"
printf '%s\n' '# T-180 — Group UI' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' > "$UI_FIX/docs/plan/phase-22/tasks/T-180.md"
printf '%s\n' '# T-200 — BE only' '- Phase: phase-22' '- Track: be' '- Status: in-progress' > "$UI_FIX/docs/plan/phase-22/tasks/T-200.md"
# ISSUE-024 regression: non-UI infra tasks whose Linked Surface is N/A with a
# clarifying parenthetical must NOT be treated as UI-bearing.
printf '%s\n' '# T-067 — Schema migration' '- Phase: phase-22' '- Track: be' '- Status: in-progress' '- Linked Surface: N/A (schema-only)' > "$UI_FIX/docs/plan/phase-22/tasks/T-067.md"
printf '%s\n' '# T-066 — Auth middleware' '- Phase: phase-22' '- Track: be' '- Status: in-progress' '- Linked Surface: N/A (server middleware behavior change)' > "$UI_FIX/docs/plan/phase-22/tasks/T-066.md"
# Counter-case: a REAL surface that happens to carry a parenthetical platform
# tag must STILL be detected as UI-bearing (the fix must not over-strip).
printf '%s\n' '# T-300 — Live view' '- Phase: phase-22' '- Track: be' '- Status: in-progress' '- Linked Surface: Spectator Live View (web)' > "$UI_FIX/docs/plan/phase-22/tasks/T-300.md"
mkdir -p "$UI_FIX/docs/uiux/refs" "$UI_FIX/docs/uiux/handoffs" "$UI_FIX/docs/uiux/visual-specs" "$UI_FIX/docs/test-cases/by-task/T-180"
cat > "$UI_FIX/docs/uiux/handoffs/T-180.md" <<'EOF'
# UI/UX Handoff - T-180

- Source: imported
- Mode: import

## Design System Source

Token evidence from Figma extraction: colors, typography, spacing, and radius.

## Reference Render

| Figma Node ID | Dimensions | SHA-256 |
|---|---|---|
| 1:1 | 1440x900 | abc123 |

## Visual Composition Contract

| Frame | Viewport | Root layout | Layer order |
|---|---|---|---|
| Group | 1440x900 | split | background -> panel |

## Asset Export Manifest

| Asset ID | Figma Node ID | Class | Status |
|---|---|---|---|
| AST-001 | 1:3 | background-image | exportable |

## Design Element Manifest

| Manifest ID | Frame / State | Figma Node ID | Role | Visible text / value | Implementation requirement | Test/accessibility hook | Notes |
|---|---|---|---|---|---|---|---|
| DEM-001 | Group / Default | 1:2 | button.action | Save | Render save action | group-save | Static |
EOF
cat > "$UI_FIX/docs/uiux/refs/T-180.md" <<'EOF'
# Design contract - T-180

- Status: Frozen

## Reference Render

| Figma Node ID | Dimensions | SHA-256 |
|---|---|---|
| 1:1 | 1440x900 | abc123 |

## Visual Composition Contract

| Frame | Viewport | Root layout | Layer order |
|---|---|---|---|
| Group | 1440x900 | split | background -> panel |

## Asset Export Manifest

| Asset ID | Figma Node ID | Class | Status |
|---|---|---|---|
| AST-001 | 1:3 | background-image | exportable |

## Design Element Manifest

| Manifest ID | Frame / State | Figma Node ID | Role | Visible text / value | Implementation requirement | Test/accessibility hook | Notes |
|---|---|---|---|---|---|---|---|
| DEM-001 | Group / Default | 1:2 | button.action | Save | Render save action | group-save | Static |

## Asset Implementation Trace Matrix

| Asset ID | Source path | Code location | Status |
|---|---|---|---|
| AST-001 | frontend/src/assets/group.webp | Group.tsx | implemented |

## Composition Implementation Trace Matrix

| Composition ID | Surface | Viewport | Code location | Status |
|---|---|---|---|---|
| CMP-001 | Group | 1440x900 | Group.tsx | implemented |

## Implementation Trace Matrix

| Manifest ID | Code location | Selector | Status |
|---|---|---|---|
| DEM-001 | frontend/src/Group.tsx | group-save | implemented |
EOF
cat > "$UI_FIX/docs/uiux/visual-specs/T-180.md" <<'EOF'
# Visual Spec - T-180

## Visual Composition Assertions

| Composition ID | Surface | Viewport | Layout assertion |
|---|---|---|---|
| CMP-001 | Group | 1440x900 | split layout and z-order match |

## Asset Assertions

| Asset ID | Assertion |
|---|---|
| AST-001 | background image is rendered |

## Design Element Assertions

| Manifest ID | Assertion | Evidence |
|---|---|---|
| DEM-001 | Save action is visible and labeled exactly | visual |
EOF
echo "# api" > "$UI_FIX/docs/test-cases/by-task/T-180/api.md"

# --- Design lineage (inherited design record) fixtures ---
# A corrective/remediation task lands on a surface another task designed. Its
# artifacts are not missing -- they are named for the originating task. T-181
# inherits T-180's COMPLETE set; T-182 inherits T-168's EMPTY one.
printf '%s\n' '# T-181 — Group UI payload fix' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: T-180' > "$UI_FIX/docs/plan/phase-22/tasks/T-181.md"
printf '%s\n' '# T-182 — inherits an incomplete record' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: T-168' > "$UI_FIX/docs/plan/phase-22/tasks/T-182.md"
printf '%s\n' '# T-183 — self-referencing lineage' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: T-183' > "$UI_FIX/docs/plan/phase-22/tasks/T-183.md"
printf '%s\n' '# T-184 — unparseable lineage' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: see the T-248 remediation thread' > "$UI_FIX/docs/plan/phase-22/tasks/T-184.md"
printf '%s\n' '# T-185 — lineage with prose' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: `T-180` (payload correction; adds and removes no visible element)' > "$UI_FIX/docs/plan/phase-22/tasks/T-185.md"

# Helper: build plan-update.json Write event
ui_pu() {
  # $1 task_id, $2 to_status, $3 cwd, $4 track (optional, default fe)
  local tid="$1" tos="$2" cwd="$3" trk="${4:-fe}"
  local content='{"task_id":"'"$tid"'","track":"'"$trk"'","from_status":"in-progress","to_status":"'"$tos"'","artifacts":["backend/src/handler.js"],"agent":"fe-dev","timestamp":"2026-06-04T00:00:00Z"}'
  python3 -c "
import json, sys
print(json.dumps({
  'tool_name':'Write',
  'tool_input':{'file_path':'$cwd/plan-update.json','content':'$content'},
  'cwd':'$cwd'
}))"
}

# === Block: UI task, all 4 artifacts missing ===
run_exit "ui-ready: T-168 no artifacts blocks ready-for-deploy" 2 "$UI_READY" "$(ui_pu T-168 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-168")"

# === Allow: UI task with all 4 artifacts ===
run_exit "ui-ready: T-180 with all artifacts allows" 0 "$UI_READY" "$(ui_pu T-180 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-180")"

# === Design lineage — a task may inherit an already-confirmed design record ===
# T-269 (2026-09-18) was correctly classified UI-bearing -- Track: fe, a real
# Figma node, design-confirmed, all true -- but its four artifacts live under
# T-248, the task it remediates. Requiring <task-id>-named copies meant
# fabricating a second record of the same design, which the operator declined
# (ISSUE-260), leaving an escape hatch as the only exit for a truthful task.
run_exit "ui-ready: T-181 inherits T-180's complete record — allows" 0 "$UI_READY" "$(ui_pu T-181 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-181")"
run_stderr_contains "ui-ready: no-lineage block advertises the field" "$UI_READY" \
  "$(ui_pu T-168 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-168")" "Design lineage: T-NNN"

# Fails closed in every direction. The lineage relocates WHICH id names the
# artifacts; it never lowers the bar, so an incomplete record at the origin
# blocks exactly as an incomplete own record would.
run_exit "ui-ready: T-182 inherits an EMPTY record — still blocks" 2 "$UI_READY" "$(ui_pu T-182 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-182")"
run_stderr_contains "ui-ready: the block names the lineage, not the task" "$UI_READY" \
  "$(ui_pu T-182 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-182")" "Design lineage: \`T-168\`"
run_stderr_contains "ui-ready: the block forbids duplicating the record" "$UI_READY" \
  "$(ui_pu T-182 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-182")" "do not create T-182-named copies"
# A self-reference is not a lineage; a value with no T-NNN is not one either.
# Both fall back to the task's own set rather than passing vacuously.
run_exit "ui-ready: self-referencing lineage falls back and blocks"  2 "$UI_READY" "$(ui_pu T-183 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-183")"
run_exit "ui-ready: unparseable lineage falls back and blocks"       2 "$UI_READY" "$(ui_pu T-184 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-184")"
# The id is extracted from prose + backticks, because that is how task headers
# are actually written.
run_exit "ui-ready: lineage id read through backticks and prose"     0 "$UI_READY" "$(ui_pu T-185 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-185")"

# === Handoff-ONLY lineage — the design/FE task split ===
# A design task owns the confirmed HANDOFF; the FE task that consumes it owns
# its OWN refs / visual-spec / by-task. Full inheritance resolved all four from
# the lineage id, so such FE tasks false-blocked with every artifact present
# and could only be promoted by hand. `handoff ONLY` moves only the handoff lookup; all
# four stay required.
mk_own_dev_artifacts() {  # $1 task id — copy T-180's refs/visual-spec/by-task under $1
  sed "s/T-180/$1/g" "$UI_FIX/docs/uiux/refs/T-180.md" > "$UI_FIX/docs/uiux/refs/$1.md"
  sed "s/T-180/$1/g" "$UI_FIX/docs/uiux/visual-specs/T-180.md" > "$UI_FIX/docs/uiux/visual-specs/$1.md"
  mkdir -p "$UI_FIX/docs/test-cases/by-task/$1" && echo "# api" > "$UI_FIX/docs/test-cases/by-task/$1/api.md"
}
# T-190 is a DESIGN task: it owns the handoff and nothing else — the real topology.
printf '%s\n' '# T-190 — design task (handoff only)' '- Phase: phase-22' '- Track: design' '- Status: done' > "$UI_FIX/docs/plan/phase-22/tasks/T-190.md"
sed "s/T-180/T-190/g" "$UI_FIX/docs/uiux/handoffs/T-180.md" > "$UI_FIX/docs/uiux/handoffs/T-190.md"
printf '%s\n' '# T-186 — FE consumes T-190 handoff' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: T-190 (handoff ONLY — refs/visual-spec/by-task are this task'"'"'s own)' > "$UI_FIX/docs/plan/phase-22/tasks/T-186.md"
mk_own_dev_artifacts T-186
printf '%s\n' '# T-187 — handoff-only, own artifacts absent' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: `T-190` handoff-only' > "$UI_FIX/docs/plan/phase-22/tasks/T-187.md"
printf '%s\n' '# T-188 — handoff-only, lineage has no handoff' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: T-168 (handoff only)' > "$UI_FIX/docs/plan/phase-22/tasks/T-188.md"
mk_own_dev_artifacts T-188
printf '%s\n' '# T-189 — prose, not the marker' '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' '- Design lineage: T-168 (the handoff is the only artifact reused)' > "$UI_FIX/docs/plan/phase-22/tasks/T-189.md"
mk_own_dev_artifacts T-189

run_exit "ui-ready: handoff-only lineage + own dev artifacts — allows" 0 "$UI_READY" "$(ui_pu T-186 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-186")"
run_exit "ui-ready: handoff-only lineage, own artifacts absent — blocks" 2 "$UI_READY" "$(ui_pu T-187 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-187")"
run_stderr_contains "ui-ready: handoff-only block names the split" "$UI_READY" \
  "$(ui_pu T-187 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-187")" "handoff ONLY"
run_stderr_contains "ui-ready: handoff-only block asks for the OWN refs" "$UI_READY" \
  "$(ui_pu T-187 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-187")" "docs/uiux/refs/T-187.md"
run_exit "ui-ready: handoff-only lineage whose handoff is missing — blocks" 2 "$UI_READY" "$(ui_pu T-188 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-188")"
run_stderr_contains "ui-ready: missing handoff is named under the lineage id" "$UI_READY" \
  "$(ui_pu T-188 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-188")" "docs/uiux/handoffs/T-168.md"
# Prose that merely mentions the handoff keeps FULL inheritance (fails closed on T-168's empty set).
run_exit "ui-ready: 'the handoff is the only…' prose is not the marker" 2 "$UI_READY" "$(ui_pu T-189 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-189")"

# === Allow: BE-only task even without artifacts ===
# === Worktree anchored by the plan-update.json path, not the event cwd ===
# The hook can fire with `cwd` = the MAIN project root (the agent's shell cwd
# resets there between tool calls) while plan-update.json is written inside the
# worktree. Artifacts committed in the worktree but not yet promoted to main
# exist ONLY there. The guard must derive the worktree from the file path, or a
# complete dispatch is falsely reported as missing every artifact.
for tid in T-190 T-191; do
  printf '%s\n' "# $tid — worktree-only artifacts" '- Phase: phase-22' '- Track: fe' '- Status: in-progress' '- Design sub-status: design-confirmed' > "$UI_FIX/docs/plan/phase-22/tasks/$tid.md"
done
UI_WT="$UI_FIX/.worktrees/fe-dev-T-190"
mkdir -p "$UI_WT/docs/uiux/refs" "$UI_WT/docs/uiux/handoffs" "$UI_WT/docs/uiux/visual-specs" "$UI_WT/docs/test-cases/by-task/T-190"
sed 's/T-180/T-190/g' "$UI_FIX/docs/uiux/handoffs/T-180.md"     > "$UI_WT/docs/uiux/handoffs/T-190.md"
sed 's/T-180/T-190/g' "$UI_FIX/docs/uiux/refs/T-180.md"         > "$UI_WT/docs/uiux/refs/T-190.md"
sed 's/T-180/T-190/g' "$UI_FIX/docs/uiux/visual-specs/T-180.md" > "$UI_WT/docs/uiux/visual-specs/T-190.md"
echo "# api" > "$UI_WT/docs/test-cases/by-task/T-190/api.md"
mkdir -p "$UI_FIX/.worktrees/fe-dev-T-191"
# $1 task_id, $2 file_path, $3 cwd
ui_pu_at() {
  local tid="$1" fp="$2" cwd="$3"
  local content='{"task_id":"'"$tid"'","track":"fe","from_status":"in-progress","to_status":"ready-for-deploy","artifacts":["frontend/src/Group.tsx"],"agent":"fe-dev","timestamp":"2026-06-04T00:00:00Z"}'
  python3 -c "
import json
print(json.dumps({'tool_name':'Write','tool_input':{'file_path':'$fp','content':'$content'},'cwd':'$cwd'}))"
}
run_exit "ui-ready: cwd=main root, artifacts only in worktree — allows (worktree from file path)" 0 "$UI_READY" \
  "$(ui_pu_at T-190 "$UI_WT/plan-update.json" "$UI_FIX")"
run_exit "ui-ready: cwd=main root, relative .worktrees/ file path — allows" 0 "$UI_READY" \
  "$(ui_pu_at T-190 ".worktrees/fe-dev-T-190/plan-update.json" "$UI_FIX")"
run_exit "ui-ready: cwd=main root, worktree has no artifacts — still blocks" 2 "$UI_READY" \
  "$(ui_pu_at T-191 "$UI_FIX/.worktrees/fe-dev-T-191/plan-update.json" "$UI_FIX")"
run_exit "ui-ready: worktree artifacts do not leak to another task's worktree" 2 "$UI_READY" \
  "$(ui_pu_at T-190 "$UI_FIX/.worktrees/fe-dev-T-191/plan-update.json" "$UI_FIX")"

run_exit "ui-ready: T-200 (be track) allows without artifacts" 0 "$UI_READY" "$(ui_pu T-200 ready-for-deploy "$UI_FIX/.worktrees/be-dev-T-200" be)"

# === ISSUE-024: Linked Surface "N/A (parenthetical)" is non-UI → allow ===
run_exit "ui-ready: T-067 N/A(schema-only) allows"        0 "$UI_READY" "$(ui_pu T-067 ready-for-deploy "$UI_FIX/.worktrees/be-dev-T-067" be)"
run_exit "ui-ready: T-066 N/A(middleware) allows"         0 "$UI_READY" "$(ui_pu T-066 ready-for-deploy "$UI_FIX/.worktrees/be-dev-T-066" be)"
# === Counter-case: real surface with a parenthetical is STILL UI → block ===
run_exit "ui-ready: T-300 real surface w/ paren blocks"   2 "$UI_READY" "$(ui_pu T-300 ready-for-deploy "$UI_FIX/.worktrees/be-dev-T-300" be)"

# === ISSUE-049 / ISSUE-181 / ISSUE-286: an EXPLICIT non-UI declaration outranks
# the track. The track fallback ran unconditionally, so a `Track: fe` task that
# declared `Design sub-status: n/a` + `Linked Surface: null` was still demanded
# four design artifacts owned by other roles. Headers are the real 4Run shapes.
ui_task() { local id="$1"; shift; printf '%s\n' "# $id" '- Phase: phase-22' "$@" > "$UI_FIX/docs/plan/phase-22/tasks/$id.md"; }
ui_task T-401 '- Track: fe' '- Status: in-progress' '- Design sub-status: n/a (non-visual Flutter controller/action wiring — the surface is T-217)' '- Linked Surface: null'
ui_task T-402 '- Track: fe (Flutter mobile)' '- Status: in-progress' '- Design sub-status: — <!-- behavioural fix on an existing surface; authors no design artifact -->' '- Design lineage: **T-499** (the save-dialog surface)' '- Linked Surface: null <!-- no composition, geometry, token or testID change -->'
ui_task T-403 '- Track: infra' '- Status: in-progress' '- Design sub-status: — <!-- infra; authors no design artifact -->' '- Linked Surface: null'
ui_task T-404 '- Track: fe' '- Status: in-progress' '- Design sub-status: n/a — pure total-time computation-correctness fix'
ui_task T-405 '- **Track:** fe' '- **Status:** in-progress' '- **Design sub-status:** **N/A**' '- **Linked Surface:** `null`'
# Counter-cases the fix must NOT exempt:
ui_task T-406 '- Track: fe' '- Status: in-progress'                                     # fields absent: fallback still fires
ui_task T-407 '- Track: fe' '- Status: in-progress' '- Design sub-status: n/a' '- Linked Surface: Recorder Save Dialog'  # one real surface wins
ui_task T-408 '- Track: be' '- Status: in-progress' '- Design sub-status: design-confirmed <!-- confirmed 2026-09-01 -->'  # comment does not hide a real status
ui_task T-409 '- **Track:** be' '- **Status:** in-progress' '- **Design sub-status:** **design-confirmed**'  # bold metadata (3c82969) still parsed
# 3c82969: `**Key:** value` left the closing `**` in the capture (`** n/a`), which
# defeated the sentinel and turned a bold-header BE task into a UI task.
ui_task T-410 '- **Track:** be' '- **Status:** in-progress' '- **Linked Surface:** N/A (schema-only)'
run_exit "ui-ready: fe + n/a + null (T-218 shape) allows"                  0 "$UI_READY" "$(ui_pu T-401 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-401")"
run_exit "ui-ready: fe + sentinel<!--comment--> + lineage (T-306) allows"  0 "$UI_READY" "$(ui_pu T-402 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-402")"
run_exit "ui-ready: infra + sentinel<!--comment--> allows"                0 "$UI_READY" "$(ui_pu T-403 ready-for-deploy "$UI_FIX/.worktrees/devops-T-403" infra)"
run_exit "ui-ready: fe + 'n/a — prose' allows"                            0 "$UI_READY" "$(ui_pu T-404 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-404")"
run_exit "ui-ready: bold **N/A** / \`null\` sentinels allow"               0 "$UI_READY" "$(ui_pu T-405 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-405")"
run_exit "ui-ready: fe with NO design fields still blocks (fallback)"     2 "$UI_READY" "$(ui_pu T-406 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-406")"
run_exit "ui-ready: one real Linked Surface outranks a sentinel"         2 "$UI_READY" "$(ui_pu T-407 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-407")"
run_exit "ui-ready: a comment does not hide a real design status"         2 "$UI_READY" "$(ui_pu T-408 ready-for-deploy "$UI_FIX/.worktrees/be-dev-T-408" be)"
run_exit "ui-ready: bold-metadata design status is still read (3c82969)"  2 "$UI_READY" "$(ui_pu T-409 ready-for-deploy "$UI_FIX/.worktrees/be-dev-T-409" be)"
run_exit "ui-ready: bold-metadata BE task with N/A surface allows (3c82969)" 0 "$UI_READY" "$(ui_pu T-410 ready-for-deploy "$UI_FIX/.worktrees/be-dev-T-410" be)"

# === Allow: to_status != ready-for-deploy ===
run_exit "ui-ready: to_status=in-progress always allows"  0 "$UI_READY" "$(ui_pu T-168 in-progress "$UI_FIX/.worktrees/fe-dev-T-168")"
run_exit "ui-ready: to_status=done always allows"         0 "$UI_READY" "$(ui_pu T-168 done "$UI_FIX/.worktrees/fe-dev-T-168")"

# === Allow: non-plan-update.json file ===
run_exit "ui-ready: non-plan-update.json passes" 0 "$UI_READY" "$(printf '{"tool_name":"Write","tool_input":{"file_path":"%s/.worktrees/fe-dev-T-168/docs/SRS.md","content":"x"},"cwd":"%s/.worktrees/fe-dev-T-168"}' "$UI_FIX" "$UI_FIX")"

# === Allow: Non-trigger tools ===
run_exit "ui-ready: Edit tool ignored"  0 "$UI_READY" '{"tool_name":"Edit","tool_input":{"file_path":"x","old_string":"a","new_string":"b"}}'
run_exit "ui-ready: Bash tool ignored"  0 "$UI_READY" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
run_exit "ui-ready: empty stdin"        0 "$UI_READY" ''
run_exit "ui-ready: malformed JSON"     0 "$UI_READY" 'not json'

# === Escape hatch ===
run_exit "ui-ready: escape hatch allows missing artifacts" 0 "$UI_READY" "$(ui_pu T-168 ready-for-deploy "$UI_FIX/.worktrees/fe-dev-T-168")" "CLAUDE_SKIP_UI_READINESS_CHECK=1"

rm -rf "$UI_FIX"

# ---------------- escape-hatch instructions (class check) ----------------
# PreToolUse hooks read the harness environment at process start. A block message
# telling the agent to `export CLAUDE_X=1` (or prefix a command with it) sends it
# down a path that can never work: the hatch looks inert, reads as a transient
# failure, and gets retried (ISSUE-206(1), ISSUE-214/219). Every hook, not one.
echo
echo "escape-hatch instructions:"
BAD_HATCH="$(grep -ln 'export CLAUDE_[A-Z_]*=1' "$HOOKS_DIR"/*.cjs 2>/dev/null | xargs -n1 basename 2>/dev/null | tr '\n' ' ')"
if [ -z "$BAD_HATCH" ]; then printf "  PASS  %s\n" "no hook tells the agent to 'export CLAUDE_*=1'"; PASS=$((PASS+1))
else printf "  FAIL  %s\n" "hooks still instruct an unreachable 'export CLAUDE_*=1': $BAD_HATCH"; FAIL=$((FAIL+1)); fi

# ---------------- summary ----------------
echo
echo "Total: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
