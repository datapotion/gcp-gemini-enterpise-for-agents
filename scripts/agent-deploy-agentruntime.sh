#!/usr/bin/env bash
# SERVICE : Agent Runtime (team-a project), via the Agent Platform Python SDK
# LAYER   : Agent runtime — agent release (5b)
# WHY     : Agent Runtime has no gcloud deploy command; deploys go through the SDK (or Terraform).
#           This wrapper keeps the SDK in its own virtualenv in Cloud Shell ($HOME, survives
#           restarts), then runs scripts/agentruntime_deploy.py as team-a's deploy identity.
#           No image build step: Agent Runtime builds the image itself from the uploaded source.
#
# Usage:  bash scripts/agent-deploy-agentruntime.sh sales-analyst
#         bash scripts/agent-deploy-agentruntime.sh sales-analyst candidate   (Phase 7b: sales-analyst-candidate)
#         DEPLOY_AS="" bash scripts/agent-deploy-agentruntime.sh sales-analyst   (deploy as yourself;
#                           in CI the build already runs as the deployer, so CI passes DEPLOY_AS="")
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

AGENT="${1:?usage: bash scripts/agent-deploy-agentruntime.sh <agent, e.g. sales-analyst>}"
VARIANT="${2:-}"   # e.g. candidate: same source, deployed as <agent>-<variant>
DEPLOY_AS="${DEPLOY_AS-sa-deploy-team-a@$TEAM_A_PROJECT_ID.iam.gserviceaccount.com}"
VENV="$HOME/.venvs/agent-platform-sdk"

if [ ! -x "$VENV/bin/python" ]; then
  echo ">> creating virtualenv $VENV (once)"
  python3 -m venv "$VENV"
fi
"$VENV/bin/pip" install -q --upgrade "google-cloud-aiplatform[agent_engines,adk]==2.12.0"
echo ">> SDK installed: $("$VENV/bin/pip" show google-cloud-aiplatform | grep '^Version')"

# The SDK uses Application Default Credentials (in Cloud Shell: your own identity, provided
# automatically) as the SOURCE identity for impersonation.
if ! "$VENV/bin/python" -c "import google.auth; google.auth.default()" >/dev/null 2>&1; then
  echo "!! no Application Default Credentials. Run once: gcloud auth application-default login"
  exit 1
fi

"$VENV/bin/python" "$ROOT/scripts/agentruntime_deploy.py" "$AGENT" \
  --project="$TEAM_A_PROJECT_ID" --region="$REGION" \
  --deploy-as="$DEPLOY_AS" --source-dir="$ROOT/agents/$AGENT" --variant="$VARIANT"
