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
#           Who may act as it: the tenant's CI (its Cloud Build trigger runs as this SA). In the POC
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
