#!/usr/bin/env bash
# SERVICE : Apigee management API (API product, developer, app)
# LAYER   : Gateway — tenant onboarding
# WHY     : The product / developer / app model in action:
#             API product "llm-standard" = the PLAN: which proxy, which env, quota, model
#             developer "<tenant>"        = the CONSUMER (a team)
#             app "<tenant>-agent"        = the thing that holds the API KEY, subscribed to the plan
#           Safe to re-run: existing objects are reused (HTTP 409 = already exists).
#
#           Phase 5a: with an AGENT name, the app is per agent ("<tenant>-<agent>": its own key,
#           its own quota counter, its own line in analytics) and the key goes STRAIGHT into the
#           agent's Secret Manager secret (created by modules/tenant). It is never printed.
#
# Usage:  bash scripts/apigee-onboard-team.sh team-a                  (team app, prints key: VM tests)
#         bash scripts/apigee-onboard-team.sh team-a sales-analyst    (agent app, key → Secret Manager)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

TENANT="${1:?usage: bash scripts/apigee-onboard-team.sh <tenant, e.g. team-a> [agent]}"
AGENT="${2:-}"
PRODUCT="llm-standard"
DEV_EMAIL="${TENANT}@agentplat.example" # an identifier for the team, not a real mailbox
APP="${TENANT}-${AGENT:-agent}"
API="https://apigee.googleapis.com/v1/organizations/${PLATFORM_PROJECT_ID}"
TOKEN="$(gcloud auth print-access-token)"

# POST JSON; print what happened; fail on anything except 2xx and 409 (already exists).
post() {
  local what="$1" path="$2" body="$3" code
  code="$(curl -sS -o /tmp/apigee-onboard.json -w '%{http_code}' -X POST "$API$path" \
    -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "$body")"
  case "$code" in
    2*)  echo ">> created  $what" ;;
    409) echo ">> exists   $what (reused)" ;;
    *)   echo "!! $what failed (HTTP $code):" >&2; cat /tmp/apigee-onboard.json >&2; exit 1 ;;
  esac
}

# 1. The PLAN: 5 requests/minute, Flash model, only the llm-gateway proxy, only env "eval".
post "API product $PRODUCT" "/apiproducts" "$(jq -n --arg model "$LLM_MODEL" '{
  name: "llm-standard",
  displayName: "LLM Standard",
  description: "Gemini via the platform gateway. 5 requests/minute per app.",
  approvalType: "auto",
  environments: ["eval"],
  proxies: ["llm-gateway"],
  quota: "5", quotaInterval: "1", quotaTimeUnit: "minute",
  attributes: [ {name: "access", value: "private"}, {name: "model", value: $model} ]
}')"

# 2. The CONSUMER.
post "developer $DEV_EMAIL" "/developers" "$(jq -n --arg email "$DEV_EMAIL" --arg t "$TENANT" '{
  email: $email, firstName: $t, lastName: "tenant", userName: $t
}')"

# 3. The APP, subscribed to the plan → Apigee generates the API key.
post "app $APP" "/developers/${DEV_EMAIL}/apps" "$(jq -n --arg app "$APP" --arg p "$PRODUCT" '{
  name: $app, apiProducts: [$p]
}')"

KEY="$(curl -sS "$API/developers/${DEV_EMAIL}/apps/${APP}" -H "Authorization: Bearer $TOKEN" \
  | jq -r '.credentials[0].consumerKey')"

if [ -z "$AGENT" ]; then
  echo
  echo "API key for $APP (treat it like a password; don't commit it):"
  echo "$KEY"
  exit 0
fi

# 4. Agent: store the key as a new version of the agent's secret. Only the agent's own service
#    account can read it (modules/tenant/agents.tf). POC: tenant team-a lives in TEAM_A_PROJECT_ID.
SECRET="llm-gateway-key-${AGENT}"
printf '%s' "$KEY" | gcloud secrets versions add "$SECRET" \
  --project="$TEAM_A_PROJECT_ID" --data-file=- >/dev/null
echo ">> stored    key of $APP in Secret Manager: $SECRET (latest version, value not shown)"
