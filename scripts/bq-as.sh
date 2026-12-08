#!/usr/bin/env bash
# SERVICE : IAM (service account impersonation) + BigQuery REST API
# LAYER   : Security testing
# WHY     : Run a BigQuery query AS a service account, without any key file.
#           gcloud asks IAM for a short-lived (1h) access token for the SA —
#           allowed only if YOU hold roles/iam.serviceAccountTokenCreator on it.
#
# Usage:  bash scripts/bq-as.sh <service-account-email> <project-that-runs-the-job> "<SQL>"
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "usage: bash scripts/bq-as.sh <sa-email> <job-project> \"<SQL>\"" >&2
  exit 1
fi
SA="$1"; JOB_PROJECT="$2"; SQL="$3"

echo ">> Getting a 1-hour token for $SA (impersonation)"
TOKEN="$(gcloud auth print-access-token --impersonate-service-account="$SA")"

echo ">> Running query as $SA, job billed to $JOB_PROJECT"
curl -s -X POST "https://bigquery.googleapis.com/bigquery/v2/projects/${JOB_PROJECT}/queries" \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d "$(jq -n --arg q "$SQL" '{query: $q, useLegacySql: false, location: "US", maxResults: 10, timeoutMs: 30000}')" \
| jq 'if .error then {http: .error.code, status: .error.status, message: .error.message}
      else {rows: [.rows[]?.f | map(.v)]} end'
