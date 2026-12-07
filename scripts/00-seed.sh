#!/usr/bin/env bash
# SERVICE : Resource Manager (projects) + Cloud Billing + Service Usage (APIs), via gcloud
# LAYER   : Foundation / landing zone
# WHY     : Terraform needs *somewhere* to start. This creates the one "platform"
#           project by hand and switches on the APIs Terraform itself calls.
#           Everything after this script is Terraform.
#
# Run in Cloud Shell (values come from the environment, never from git):
#   export PLATFORM_PROJECT_ID="agentplat-platform-<suffix>"   # globally unique
#   export BILLING_ACCOUNT_ID="$(gcloud billing accounts list --format='value(name.basename())' --limit=1)"
#     (takes your first billing account; check with: echo $BILLING_ACCOUNT_ID)
#   bash scripts/00-seed.sh
set -euo pipefail

PLATFORM_PROJECT_ID="${PLATFORM_PROJECT_ID:-}"
BILLING_ACCOUNT_ID="${BILLING_ACCOUNT_ID:-}"

if [[ -z "$PLATFORM_PROJECT_ID" || -z "$BILLING_ACCOUNT_ID" ]]; then
  echo "Set PLATFORM_PROJECT_ID and BILLING_ACCOUNT_ID first (see the header of this script)." >&2
  exit 1
fi

echo ">> Creating platform project: $PLATFORM_PROJECT_ID"
gcloud projects create "$PLATFORM_PROJECT_ID" --name="Agent Platform - platform"

echo ">> Linking billing account"
gcloud billing projects link "$PLATFORM_PROJECT_ID" --billing-account="$BILLING_ACCOUNT_ID"

gcloud config set project "$PLATFORM_PROJECT_ID"

echo ">> Enabling the APIs Terraform needs to talk to GCP"
# cloudresourcemanager : create/read projects
# serviceusage         : enable other APIs (google_project_service)
# cloudbilling         : link billing to new projects
# billingbudgets       : budget alerts
# iam                  : service accounts and role bindings
# storage              : the Terraform state bucket
gcloud services enable \
  cloudresourcemanager.googleapis.com \
  serviceusage.googleapis.com \
  cloudbilling.googleapis.com \
  billingbudgets.googleapis.com \
  iam.googleapis.com \
  storage.googleapis.com

echo ">> Done. Next: cd terraform/bootstrap && cp terraform.tfvars.example terraform.tfvars"
