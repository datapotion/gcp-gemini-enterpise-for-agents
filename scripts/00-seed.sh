#!/usr/bin/env bash
# SERVICE : Resource Manager (projects) + Cloud Billing + Service Usage (APIs), via gcloud
# LAYER   : Foundation / landing zone
# WHY     : Terraform needs *somewhere* to start. This creates the one "platform"
#           project by hand and switches on the APIs Terraform itself calls.
#           Everything after this script is Terraform.
#
# Run in Cloud Shell:   bash scripts/00-seed.sh
set -euo pipefail

# ---- EDIT THESE ------------------------------------------------------------
# Project IDs are GLOBALLY unique across all of GCP. Add your initials/digits.
PLATFORM_PROJECT_ID="agentplat-platform-CHANGEME"
# Find yours with:  gcloud billing accounts list
BILLING_ACCOUNT_ID="XXXXXX-XXXXXX-XXXXXX"
# ----------------------------------------------------------------------------

if [[ "$PLATFORM_PROJECT_ID" == *CHANGEME* || "$BILLING_ACCOUNT_ID" == XXXXXX* ]]; then
  echo "Edit PLATFORM_PROJECT_ID and BILLING_ACCOUNT_ID at the top of this script first." >&2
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
