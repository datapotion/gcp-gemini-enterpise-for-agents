#!/usr/bin/env bash
# SERVICE : BigQuery (bq CLI) over the gateway usage log and the Cloud Billing export
# LAYER   : Cost — showback and chargeback reports (Phase 8b, ADR-015)
# WHY     : One command per question a platform owner gets asked about money:
#             tokens      who used how many tokens, per app, model and day   (gateway log)
#             blocked     tokens paid for answers the guardrail blocked      (gateway log)
#             services    cost by project and service                        (billing export)
#             outside     model spend that bypassed the gateway              (billing export)
#             chargeback  the platform's model bill split per app by tokens  (both, joined)
#           The SQL lives in observability/sql/, reviewed like code.
#
# Usage:  bash scripts/cost-report.sh <tokens|blocked|services|outside|chargeback> [days, default 7]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

REPORT="${1:?usage: bash scripts/cost-report.sh <tokens|blocked|services|outside|chargeback> [days]}"
DAYS="${2:-7}"

case "$REPORT" in
  tokens)     SQL_FILE="01_tokens_by_app.sql" ;;
  blocked)    SQL_FILE="02_blocked_but_billed.sql" ;;
  services)   SQL_FILE="03_cost_by_project_service.sql" ;;
  outside)    SQL_FILE="04_model_spend_outside_gateway.sql" ;;
  chargeback) SQL_FILE="05_chargeback.sql" ;;
  *) echo "!! unknown report: $REPORT (tokens|blocked|services|outside|chargeback)" >&2; exit 1 ;;
esac

# Table names can't be query parameters in BigQuery, so the project ID is filled in as text;
# the number of days is a real parameter (@days).
QUERY="$(sed "s/@@PLATFORM@@/$PLATFORM_PROJECT_ID/g" "$ROOT/observability/sql/$SQL_FILE")"

echo ">> $REPORT, last $DAYS days ($SQL_FILE)"
bq query --project_id="$PLATFORM_PROJECT_ID" --use_legacy_sql=false --max_rows=100 \
  --parameter="days:INT64:$DAYS" "$QUERY"
