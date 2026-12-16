# SERVICE : IAM (the tenant team's deploy identity)
# LAYER   : Security / governance — platform/tenant boundary (ADR-010)
# WHY     : The platform team owns this repo: networks, firewall, gateway, identities, secrets.
#           The tenant team ships its agents and its tables on its own schedule, through its own
#           pipeline — which runs as THIS identity, sa-deploy-<tenant>. It can:
#             - deploy and update Cloud Run services in the tenant project     (run.developer)
#             - deploy them AS the tenant's agent identities, and only those   (serviceAccountUser
#                                                                               on each agt-* SA)
#             - manage tables and views inside the tenant's dataset            (dataEditor, dataset)
#           It can NOT: change networks or firewall rules, create service accounts, grant IAM,
#           read secrets, or touch any other project. Those stay with the platform.
#
#           Who may act as it: the tenant's CI identity sa-ci-<tenant> borrows it (Phase 7b). In the POC
#           you impersonate it, granted by hand like in Phase 1, so no email ends up in git.
#           GAP (break-it test): IAM can't control deploy FLAGS, so this identity can still deploy
#           with --vpc-egress=private-ranges-only. With an organisation, the org policy
#           run.allowedVPCEgress closes that.

resource "google_service_account" "deployer" {
  project      = var.project_id
  account_id   = "sa-deploy-${var.tenant}"
  display_name = "Deploy identity of ${var.tenant} (its CI/CD pipeline)"
}

locals {
  deployer_member = "serviceAccount:${google_service_account.deployer.email}"
}

resource "google_project_iam_member" "deployer_run" {
  project = var.project_id
  role    = "roles/run.developer"
  member  = local.deployer_member
}

# "actAs": deploying a service that RUNS AS agt-x requires permission to use agt-x.
# Granted per agent SA, not on the project: the deployer can't run things as any other identity.
resource "google_service_account_iam_member" "deployer_acts_as_agents" {
  for_each = google_service_account.agents

  service_account_id = each.value.name
  role               = "roles/iam.serviceAccountUser"
  member             = local.deployer_member
}

# The team owns what is INSIDE its dataset (tables, views, dbt models); the platform owns the
# dataset itself: location, who may read it, labels.
resource "google_bigquery_dataset_iam_member" "deployer_edits_team_data" {
  project    = var.project_id
  dataset_id = google_bigquery_dataset.sales.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = local.deployer_member
}

# Phase 5b: the deployer creates and updates AGENT RUNTIME agents (API name: reasoningEngines).
# Why a custom role and not roles/aiplatform.user: aiplatform.user also lets you CALL MODELS
# directly, so the tenant pipeline could bypass the gateway (no key, no quota, no Model Armor).
# This role can manage agents and nothing else on the Agent Platform.
# If a deploy is refused naming a permission not listed here: least privilege found the honest
# way. Add it here and to ADR-010.
resource "google_project_iam_custom_role" "agent_runtime_deployer" {
  project     = var.project_id
  role_id     = "agentRuntimeDeployer"
  title       = "Agent Runtime deployer"
  description = "Create, update, list and delete Agent Runtime agents. No model access."
  permissions = [
    "aiplatform.reasoningEngines.create",
    "aiplatform.reasoningEngines.get",
    "aiplatform.reasoningEngines.list",
    "aiplatform.reasoningEngines.update",
    "aiplatform.reasoningEngines.delete",
  ]

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "deployer_agent_runtime" {
  project = var.project_id
  role    = google_project_iam_custom_role.agent_runtime_deployer.id
  member  = local.deployer_member
}
