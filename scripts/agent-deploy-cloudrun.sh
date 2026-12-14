#!/usr/bin/env bash
# SERVICE : Cloud Run (team-a project)
# LAYER   : Agent runtime — agent release, step 2 of 2
# WHY     : Runs the agent image as a Cloud Run service. Every flag below is a platform decision:
#             --service-account   the agent's OWN identity (agt-<agent>), not a default account
#             --network/--subnet  Direct VPC egress: the service sends traffic INTO team-a's VPC
#             --vpc-egress        all-traffic = EVERYTHING goes through the VPC, so Phase 3's
#                                 firewall + restricted DNS apply. (private-ranges-only would let
#                                 internet and Google API traffic bypass them: break-it test.)
#             --set-secrets       gateway key from Secret Manager → env var, read by the agent's SA
#             --no-allow-unauthenticated  callers need IAM (roles/run.invoker); no anonymous access
#             --max-instances 1   sessions live in memory (main.py), so keep one instance (POC)
#
#           WHO deploys: the TENANT's deploy identity, sa-deploy-team-a (modules/tenant/deployer.tf),
#           not you and not the platform's Terraform identity (ADR-010). In production team-a's own
#           pipeline runs as it; here you impersonate it. DEPLOY_AS="" deploys as yourself.
#
# Usage:  bash scripts/agent-deploy-cloudrun.sh sales-analyst
#         EGRESS=private-ranges-only bash scripts/agent-deploy-cloudrun.sh sales-analyst   (break-it)
#         IMAGE=<full image ref> bash scripts/agent-deploy-cloudrun.sh sales-analyst      (other build)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/config/poc.env"

AGENT="${1:?usage: bash scripts/agent-deploy-cloudrun.sh <agent, e.g. sales-analyst>}"
EGRESS="${EGRESS:-all-traffic}"
DEPLOY_AS="${DEPLOY_AS-sa-deploy-team-a@$TEAM_A_PROJECT_ID.iam.gserviceaccount.com}"
AS_FLAG=()
if [ -n "$DEPLOY_AS" ]; then AS_FLAG=(--impersonate-service-account="$DEPLOY_AS"); fi

TAG="$(git -C "$ROOT" rev-parse --short HEAD)"
if [ -n "$(git -C "$ROOT" status --porcelain -- "agents/$AGENT")" ]; then TAG="$TAG-dirty"; fi
IMAGE="${IMAGE:-$REGION-docker.pkg.dev/$PLATFORM_PROJECT_ID/agents/$AGENT:$TAG}"

echo ">> deploying $AGENT  image=$IMAGE  egress=$EGRESS  as=${DEPLOY_AS:-you}"
gcloud run deploy "$AGENT" "${AS_FLAG[@]}" \
  --project="$TEAM_A_PROJECT_ID" \
  --region="$REGION" \
  --image="$IMAGE" \
  --service-account="agt-$AGENT@$TEAM_A_PROJECT_ID.iam.gserviceaccount.com" \
  --network=vpc-team-a \
  --subnet="snet-team-a-$REGION" \
  --vpc-egress="$EGRESS" \
  --set-secrets="LLM_GATEWAY_KEY=llm-gateway-key-$AGENT:latest" \
  --set-env-vars="LLM_GATEWAY_URL=https://llm.platform.internal/v1/llm,TEAM_PROJECT_ID=$TEAM_A_PROJECT_ID,SALES_DATASET=team_a_sales" \
  --no-allow-unauthenticated \
  --ingress=all \
  --min-instances=0 \
  --max-instances=1 \
  --memory=1Gi \
  --labels="team=team-a,agent=$AGENT,managed-by=script"

URL="$(gcloud run services describe "$AGENT" --project="$TEAM_A_PROJECT_ID" --region="$REGION" --format='value(status.url)')"
echo
echo ">> deployed: $URL"
echo "   ask it:  bash scripts/agent-ask.sh $AGENT \"How many orders are in each status?\""
