#!/usr/bin/env bash
# SERVICE : Cloud Run (calling the ADK API server)
# LAYER   : Test helper
# WHY     : Talks to the agent the way any client would: with an IAM identity token (the service
#           refuses anonymous calls), create a session, send one message, print what happened:
#           each tool call, each tool result, and the final answer.
#
# Usage:  bash scripts/agent-ask.sh sales-analyst "How many orders are in each status?" [session-id]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

AGENT="${1:?usage: bash scripts/agent-ask.sh <agent> \"<question>\" [session-id]}"
QUESTION="${2:?usage: bash scripts/agent-ask.sh <agent> \"<question>\" [session-id]}"
SESSION="${3:-s-$(date +%s)}"
APP="${AGENT//-/_}" # ADK app name = Python package name (sales_analyst)
USER_ID="cli-user"

URL="${URL:-$(gcloud run services describe "$AGENT" --project="$TEAM_A_PROJECT_ID" --region="$REGION" --format='value(status.url)')}"
TOKEN="$(gcloud auth print-identity-token)"

# Create the session (re-using an existing ID returns an error we can ignore).
curl -sS -o /dev/null -X POST "$URL/apps/$APP/users/$USER_ID/sessions/$SESSION" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{}' || true

echo ">> session $SESSION"
START=$(date +%s)
curl -sS -X POST "$URL/run" -o /tmp/agent-run.json -w ">> HTTP %{http_code}\n" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "$(jq -n --arg app "$APP" --arg u "$USER_ID" --arg s "$SESSION" --arg q "$QUESTION" '{
        app_name: $app, user_id: $u, session_id: $s,
        new_message: {role: "user", parts: [{text: $q}]} }')"
echo ">> took $(( $(date +%s) - START ))s"

# Errors (e.g. a guardrail block surfacing as HTTP 500) may come back as plain text, not JSON.
if ! jq -e . /tmp/agent-run.json >/dev/null 2>&1; then
  echo "RAW         $(head -c 500 /tmp/agent-run.json)"
  echo "            (not JSON: check the agent's logs: gcloud run services logs read $AGENT ...)"
  exit 0
fi

# Events, one line each: tool call → tool result → answer. Raw response in /tmp/agent-run.json.
jq -r '
  if type == "array" then .[] | (.content.parts // [])[] |
    if .functionCall then "TOOL CALL   \(.functionCall.name)(\(.functionCall.args | tostring))"
    elif .functionResponse then "TOOL RESULT \(.functionResponse.response | tostring | .[0:300])"
    elif .text then "ANSWER      \(.text)"
    else empty end
  else "RESPONSE    \(tostring | .[0:500])" end' /tmp/agent-run.json
