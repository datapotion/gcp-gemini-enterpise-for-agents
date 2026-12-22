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

# run_sql <sql file> [extra bq query flags]
# Table names can't be query parameters in BigQuery, so the project ID is filled in as text; the
# number of days is a real parameter (@days). The SQL goes in on stdin: as an argument, bq reads
# its leading "--" comment as a command-line flag and fails.
run_sql() {
  local sql_file="$1"; shift
  sed "s/@@PLATFORM@@/$PLATFORM_PROJECT_ID/g" "$ROOT/observability/sql/$sql_file" \
    | bq --quiet query --project_id="$PLATFORM_PROJECT_ID" --use_legacy_sql=false --max_rows=100 \
        --parameter="days:INT64:$DAYS" "$@"
}

echo ">> $REPORT, last $DAYS days ($SQL_FILE)"
if [ "$REPORT" != "chargeback" ]; then
  run_sql "$SQL_FILE"
  exit 0
fi

# Chargeback = two queries, because the two datasets are in different locations (see 05a).
COST_ROW="$(run_sql 05a_platform_model_cost.sql --format=csv | tail -n +2)"
if [ -z "$COST_ROW" ]; then
  echo "!! no model cost for $PLATFORM_PROJECT_ID in the billing export yet (it lags by hours)" >&2
  exit 1
fi
IFS=, read -r PLATFORM_COST BILLING_CURRENCY <<< "$COST_ROW"
echo ">> the platform's model bill: $PLATFORM_COST $BILLING_CURRENCY"
run_sql "$SQL_FILE" --parameter="platform_cost:FLOAT64:$PLATFORM_COST" \
  --parameter="billing_currency:STRING:$BILLING_CURRENCY"
