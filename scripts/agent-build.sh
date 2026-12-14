#!/usr/bin/env bash
# SERVICE : Cloud Build (image build) → Artifact Registry (platform project)
# LAYER   : Deployment — agent release, step 1 of 2
# WHY     : Builds agents/<agent>/ into a container image IN THE CLOUD, as sa-cloudbuild-agents
#           (bootstrap/agent_build.tf), and pushes it to the shared "agents" repo.
#           Nothing is built or installed on your machine.
#           Tag = git commit, so every image can be traced back to the exact code.
#
# Usage:  bash scripts/agent-build.sh sales-analyst
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

AGENT="${1:?usage: bash scripts/agent-build.sh <agent, e.g. sales-analyst>}"
DIR="$ROOT/agents/$AGENT"
[ -d "$DIR" ] || { echo "!! no such agent folder: $DIR" >&2; exit 1; }

TAG="$(git -C "$ROOT" rev-parse --short HEAD)"
# Uncommitted changes in the agent folder? Say so in the tag: the image != any commit.
if [ -n "$(git -C "$ROOT" status --porcelain -- "agents/$AGENT")" ]; then TAG="$TAG-dirty"; fi
IMAGE="$REGION-docker.pkg.dev/$PLATFORM_PROJECT_ID/agents/$AGENT:$TAG"
BUILD_SA="sa-cloudbuild-agents@$PLATFORM_PROJECT_ID.iam.gserviceaccount.com"

echo ">> building $IMAGE"
# beta: streams the logs from Cloud Logging (cloudbuild.yaml uses CLOUD_LOGGING_ONLY); the GA command
# only streams from Cloud Storage and would show nothing, including the show-versions step.
gcloud beta builds submit "$DIR" \
  --project="$PLATFORM_PROJECT_ID" \
  --region="$REGION" \
  --config="$DIR/cloudbuild.yaml" \
  --substitutions="_IMAGE=$IMAGE" \
  --service-account="projects/$PLATFORM_PROJECT_ID/serviceAccounts/$BUILD_SA" \
  --gcs-source-staging-dir="gs://$PLATFORM_PROJECT_ID-agent-builds/source"

echo
echo ">> image ready: $IMAGE"
echo "   deploy it with: bash scripts/agent-deploy-cloudrun.sh $AGENT"
