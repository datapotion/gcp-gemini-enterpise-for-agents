#!/usr/bin/env bash
# SERVICE : Terraform (per-session stacks)
# LAYER   : Cost control
# WHY     : Create / destroy the things billed by the hour (NAT, later GKE) around
#           a practice session. Each session stack has its own state:
#           gs://<bucket>/sessions/<name>
#
# Usage:  bash scripts/session.sh up   <name>
#         bash scripts/session.sh down <name>
#         AUTO_APPROVE=1 bash scripts/session.sh down <name>   (no yes/no prompt)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

ACTION="${1:-}"
NAME="${2:-}"
DIR="$ROOT/terraform/sessions/$NAME"

if [[ ! "$ACTION" =~ ^(up|down)$ || -z "$NAME" || ! -d "$DIR" ]]; then
  echo "usage: bash scripts/session.sh up|down <name>" >&2
  echo "available sessions: $(ls "$ROOT/terraform/sessions" | tr '\n' ' ')" >&2
  exit 1
fi

export TF_VAR_platform_project_id="$PLATFORM_PROJECT_ID"
export TF_VAR_team_a_project_id="$TEAM_A_PROJECT_ID"
export TF_VAR_region="$REGION"

APPROVE=()
[[ "${AUTO_APPROVE:-0}" == "1" ]] && APPROVE=(-auto-approve)

cd "$DIR"
echo ">> [$NAME] terraform init (state: gs://$STATE_BUCKET/sessions/$NAME)"
terraform init -input=false -reconfigure \
  -backend-config="bucket=$STATE_BUCKET" \
  -backend-config="prefix=sessions/$NAME" >/dev/null

if [[ "$ACTION" == "up" ]]; then
  terraform apply -input=false "${APPROVE[@]}"
else
  terraform destroy -input=false "${APPROVE[@]}"
fi
