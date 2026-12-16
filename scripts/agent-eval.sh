#!/usr/bin/env bash
# SERVICE : Agent Runtime (agent under test) + BigQuery (ground truth) + Gen AI evaluation service
# LAYER   : Evaluation — release gate (Phase 7a)
# WHY     : Runs the agent's golden dataset (agents/<agent>/eval/golden.jsonl) against the DEPLOYED
#           agent, scores it, and compares with eval/thresholds.json. Exit code 0 = gate passed,
#           1 = failed: the same script becomes the CI gate in 7b.
#           Runs as YOU (ADC) in 7a. Your identity calls the agent, reads BigQuery and calls the
#           judge model. The agent itself still runs as agt-<agent>, through the gateway.
#           Takes ~5 minutes: the gateway quota is 5 requests/minute, so questions are paced.
#           7b (CI): EVAL_TARGET picks the deployed agent to test (the candidate) while the golden
#           data still comes from agents/<agent>/eval; EVAL_RUN_AS runs it as the eval identity.
#
# Usage:  bash scripts/agent-eval.sh sales-analyst
#         bash scripts/agent-eval.sh sales-analyst --only F2,S1      (a subset, quicker)
#         bash scripts/agent-eval.sh sales-analyst --no-judge        (deterministic checks only)
#         EVAL_TARGET=sales-analyst-candidate EVAL_RUN_AS=sa-eval-team-a@<project>.iam.gserviceaccount.com \
#           bash scripts/agent-eval.sh sales-analyst                (7b: what the PR pipeline runs)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

AGENT="${1:?usage: bash scripts/agent-eval.sh <agent, e.g. sales-analyst> [--only IDS] [--no-judge]}"
shift
EVAL_DIR="$ROOT/agents/$AGENT/eval"
EVAL_TARGET="${EVAL_TARGET:-$AGENT}"   # display name of the deployed agent to test
EVAL_RUN_AS="${EVAL_RUN_AS:-}"          # empty = your ADC
VENV="$HOME/.venvs/agent-platform-sdk"   # same virtualenv as the Agent Runtime deploy

if [ ! -x "$VENV/bin/python" ]; then
  echo ">> creating virtualenv $VENV (once)"
  python3 -m venv "$VENV"
fi
# Same pinned SDK as the deploy, plus the evaluation extra (pandas, judge client).
"$VENV/bin/pip" install -q --upgrade "google-cloud-aiplatform[agent_engines,adk,evaluation]==2.12.0"

# The judge needs credentials that carry an email: a user login or a service account (CI).
# Cloud Shell's BUILT-IN credentials come from a metadata server without one, and the SDK fails
# with "service account info is missing 'email' field". A one-time login fixes it.
ADC_KIND="$("$VENV/bin/python" -c "import google.auth; c, _ = google.auth.default(); print(type(c).__module__)" 2>/dev/null || echo none)"
if [ "$ADC_KIND" = "none" ] || { [[ " $* " != *" --no-judge "* ]] && [ "${CLOUD_SHELL:-}" = "true" ] && [[ "$ADC_KIND" == *compute_engine* ]]; }; then
  echo "!! Application Default Credentials missing or Cloud Shell built-in ($ADC_KIND)."
  echo "   Run once: gcloud auth application-default login"
  exit 1
fi

PYTHONPATH="$ROOT/scripts" "$VENV/bin/python" -m agent_eval "$EVAL_TARGET" \
  --project="$TEAM_A_PROJECT_ID" --region="$REGION" \
  --golden="$EVAL_DIR/golden.jsonl" --thresholds="$EVAL_DIR/thresholds.json" \
  --judge-model="$LLM_MODEL" --run-as="$EVAL_RUN_AS" "$@"
