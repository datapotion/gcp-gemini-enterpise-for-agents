#!/usr/bin/env bash
# SERVICE : Agent Runtime (agent under test) + BigQuery (ground truth) + Gen AI evaluation service
# LAYER   : Evaluation — release gate (Phase 7a)
# WHY     : Runs the agent's golden dataset (agents/<agent>/eval/golden.jsonl) against the DEPLOYED
#           agent, scores it, and compares with eval/thresholds.json. Exit code 0 = gate passed,
#           1 = failed: the same script becomes the CI gate in 7b.
#           Runs as YOU (ADC) in 7a. Your identity calls the agent, reads BigQuery and calls the
#           judge model. The agent itself still runs as agt-<agent>, through the gateway.
#           Takes ~5 minutes: the gateway quota is 5 requests/minute, so questions are paced.
#
# Usage:  bash scripts/agent-eval.sh sales-analyst
#         bash scripts/agent-eval.sh sales-analyst --only F2,S1      (a subset, quicker)
#         bash scripts/agent-eval.sh sales-analyst --no-judge        (deterministic checks only)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

AGENT="${1:?usage: bash scripts/agent-eval.sh <agent, e.g. sales-analyst> [--only IDS] [--no-judge]}"
shift
EVAL_DIR="$ROOT/agents/$AGENT/eval"
VENV="$HOME/.venvs/agent-platform-sdk"   # same virtualenv as the Agent Runtime deploy

if [ ! -x "$VENV/bin/python" ]; then
  echo ">> creating virtualenv $VENV (once)"
  python3 -m venv "$VENV"
fi
# Same pinned SDK as the deploy, plus the evaluation extra (pandas, judge client).
"$VENV/bin/pip" install -q --upgrade "google-cloud-aiplatform[agent_engines,adk,evaluation]==2.12.0"

if ! "$VENV/bin/python" -c "import google.auth; google.auth.default()" >/dev/null 2>&1; then
  echo "!! no Application Default Credentials. Run once: gcloud auth application-default login"
  exit 1
fi

PYTHONPATH="$ROOT/scripts" "$VENV/bin/python" -m agent_eval "$AGENT" \
  --project="$TEAM_A_PROJECT_ID" --region="$REGION" \
  --golden="$EVAL_DIR/golden.jsonl" --thresholds="$EVAL_DIR/thresholds.json" "$@"
