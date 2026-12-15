#!/usr/bin/env bash
# SERVICE : Agent Runtime REST API (reasoningEngines :query / :streamQuery)
# LAYER   : Test helper (5b)
# WHY     : Talks to the agent the way any client would: with YOUR IAM access token (Agent Runtime
#           has no public URL and no anonymous access; callers need aiplatform.reasoningEngines.query).
#           Without a session ID it creates a MANAGED session first and prints its ID: pass it back
#           as the 3rd argument to continue the same conversation, minutes or days later.
#
# Usage:  bash scripts/agent-ask-agentruntime.sh sales-analyst "How many orders are in each status?" [session-id]
#         bash scripts/agent-ask-agentruntime.sh sales-analyst --sessions      (list this user's sessions)
#         bash scripts/agent-ask-agentruntime.sh sales-analyst --memories "what does the user care about"
#                                                     (search this user's long-term memories)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

AGENT="${1:?usage: bash scripts/agent-ask-agentruntime.sh <agent> \"<question>\" [session-id]}"
QUESTION="${2:?usage: bash scripts/agent-ask-agentruntime.sh <agent> \"<question>\" [session-id]}"
SESSION="${3:-}"
USER_ID="cli-user"

API="https://$REGION-aiplatform.googleapis.com/v1/projects/$TEAM_A_PROJECT_ID/locations/$REGION"
TOKEN="$(gcloud auth print-access-token)"
AUTH=(-H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json")

# Find the agent by display name (its ID is a number Agent Runtime chose).
NAME="${NAME:-$(curl -sS "${AUTH[@]}" "$API/reasoningEngines" \
  | jq -r --arg a "$AGENT" '[.reasoningEngines[]? | select(.displayName == $a)][0].name // empty')}"
if [ -z "$NAME" ]; then echo "!! no Agent Runtime agent named $AGENT in $TEAM_A_PROJECT_ID/$REGION"; exit 1; fi
URL="https://$REGION-aiplatform.googleapis.com/v1/$NAME"

query() {  # class method + input JSON → :query (one JSON answer)
  curl -sS -X POST "${AUTH[@]}" "$URL:query" -d "$(jq -n --arg m "$1" --argjson i "$2" '{class_method: $m, input: $i}')"
}

if [ "$QUESTION" = "--sessions" ]; then
  query async_list_sessions "$(jq -n --arg u "$USER_ID" '{user_id: $u}')" \
    | jq -r '.output.sessions[]? | "\(.id)  last update \((.lastUpdateTime // .last_update_time // "?") | if type == "number" then (floor | todate) else . end)"'
  exit 0
fi

if [ "$QUESTION" = "--memories" ]; then
  FOUND="$(query async_search_memory "$(jq -n --arg u "$USER_ID" --arg q "${3:-preferences}" '{user_id: $u, query: $q}')")"
  echo "$FOUND" | jq -r '.output.memories[]? | "- \(.timestamp // "" | .[0:19])  \(((.content.parts // [])[0].text // .memory.fact // .fact // (. | tostring))[0:300])"' 2>/dev/null \
    | grep . || echo "no memories parsed. Raw answer: $(echo "$FOUND" | head -c 500)"
  echo "(none yet? generation runs in the background: give it a minute)"
  exit 0
fi

if [ -z "$SESSION" ]; then
  CREATED="$(query async_create_session "$(jq -n --arg u "$USER_ID" '{user_id: $u}')")"
  SESSION="$(echo "$CREATED" | jq -r '.output.id // empty' 2>/dev/null || true)"
  if [ -z "$SESSION" ]; then echo "!! could not create a session: $(echo "$CREATED" | head -c 500)"; exit 1; fi
fi
echo ">> agent   $NAME"
echo ">> session $SESSION   (continue it: add it as 3rd argument)"

START=$(date +%s)
curl -sS -N -X POST "${AUTH[@]}" "$URL:streamQuery?alt=sse" -o /tmp/agentrt-run.txt -w ">> HTTP %{http_code}\n" \
  -d "$(jq -n --arg u "$USER_ID" --arg s "$SESSION" --arg q "$QUESTION" '{
        class_method: "async_stream_query",
        input: {user_id: $u, session_id: $s, message: $q} }')"
echo ">> took $(( $(date +%s) - START ))s"

# The answer is a stream of events (SSE "data: {...}" lines, or bare JSON lines). One line per
# event part: tool call → tool result → answer. Raw stream in /tmp/agentrt-run.txt.
sed -e 's/^data: //' /tmp/agentrt-run.txt | grep -v '^\s*$' | jq -rR '
  (try fromjson catch null) as $e |
  if $e == null then "RAW         \(.[0:300])"
  elif $e.error then "ERROR       \($e.error | tostring | .[0:500])"
  elif $e.error_code or $e.errorCode then "ERROR       \($e.error_code // $e.errorCode): \($e.error_message // $e.errorMessage // $e.message)"
  elif ($e.content == null) then "EVENT       \($e | tostring | .[0:300])"
  else ($e.content.parts // [])[] |
    if .function_call or .functionCall then (.function_call // .functionCall) as $f | "TOOL CALL   \($f.name)(\($f.args | tostring))"
    elif .function_response or .functionResponse then "TOOL RESULT \((.function_response // .functionResponse).response | tostring | .[0:300])"
    elif .text then "ANSWER      \(.text)"
    else empty end
  end'
