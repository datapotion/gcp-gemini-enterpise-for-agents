#!/usr/bin/env bash
# SERVICE : Terraform + gcloud
# LAYER   : Cost control
# WHY     : Run at the end of every practice day. Destroys every per-session stack,
#           then lists the hourly-billed things that could still be running
#           (including anything created by hand with gcloud, like test VMs).
#
# Usage:  bash scripts/end-of-day.sh
set -uo pipefail   # no -e: keep going and report even if one step fails

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

for dir in "$ROOT"/terraform/sessions/*/; do
  name="$(basename "$dir")"
  echo "================ destroying session: $name ================"
  AUTO_APPROVE=1 bash "$ROOT/scripts/session.sh" down "$name" || echo "!! $name: destroy FAILED — check it"
done

echo
echo "================ still running? (should all be empty) ================"
for p in "$PLATFORM_PROJECT_ID" "$TEAM_A_PROJECT_ID"; do
  echo "--- $p: VMs"
  gcloud compute instances list --project="$p" --format="table(name,zone.basename(),status)" 2>/dev/null
  echo "--- $p: Cloud Routers / NAT"
  gcloud compute routers list --project="$p" --format="table(name,region.basename())" 2>/dev/null
  echo "--- $p: GKE clusters"
  gcloud container clusters list --project="$p" --format="table(name,location,status)" 2>/dev/null \
    || echo "(GKE API not enabled — nothing to list)"
done

# Phase 5b: Agent Runtime agents bill per instance while an instance runs. Ours deploy with
# min_instances 0 (scale to zero), so they may stay; this shows them, with their minimum.
echo "--- $TEAM_A_PROJECT_ID: Agent Runtime agents (min instances should be 0)"
curl -sS -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  "https://$REGION-aiplatform.googleapis.com/v1/projects/$TEAM_A_PROJECT_ID/locations/$REGION/reasoningEngines" 2>/dev/null \
  | jq -r '.reasoningEngines[]? | "\(.displayName)  min_instances=\(.spec.deploymentSpec.minInstances // "not in the answer: check the console")"' \
  || echo "(Agent Platform API not enabled — nothing to list)"
