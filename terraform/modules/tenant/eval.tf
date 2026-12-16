# SERVICE : IAM (the tenant's EVAL identity) + Gen AI evaluation service + BigQuery
# LAYER   : Security / governance — release gate (Phase 7b, ADR-013)
# WHY     : The eval gate (scripts/agent_eval/) does three things, all as THIS identity:
#             - calls the candidate agent through the Agent Runtime API, like a client
#             - reads the ground truth from the tenant's BigQuery dataset
#             - runs the LLM judge in the evaluation service, which calls Gemini DIRECTLY
#           The last one needs direct model access: the very bypass of the gateway that the
#           deploy identity must never have (ADR-010). So it is a SEPARATE identity:
#             sa-deploy-<tenant>  can change agents,  can't call models
#             sa-eval-<tenant>    can call models,    isn't used to deploy (see GAP below)
#           Who may act as it: only the deploy identity (the tenant's pipeline), by impersonation,
#           for the eval step. In the POC you can also impersonate it by hand (granted with gcloud,
#           so no email ends up in git).
#           HONEST LIMIT: the deployer may impersonate this identity, so it can REACH model access in
#           two steps. The split still buys audit clarity (logs name the eval identity for every
#           judge call) and stops accidents, but it is not a hard wall. A hard wall = the eval runs
#           under an identity the tenant pipeline can't borrow (a platform-run eval service, or a
#           separate build whose trigger runs as sa-eval).
#           GAP (least privilege, follow-up): roles/aiplatform.user is broad. It covers the judge
#           and calling agents, but also creating agents and other Agent Platform resources. The
#           next step is a custom role with only what a run uses, found the honest way: from the
#           permission errors of a run with less (like agentRuntimeDeployer, deployer.tf).

resource "google_service_account" "eval" {
  project      = var.project_id
  account_id   = "sa-eval-${var.tenant}"
  display_name = "Eval identity of ${var.tenant} (release gate: calls agents, reads truth, runs the judge)"
}

locals {
  eval_member = "serviceAccount:${google_service_account.eval.email}"
}

# Judge (evaluation service + Gemini) and calling agents (reasoningEngines.query).
resource "google_project_iam_member" "eval_agent_platform" {
  project = var.project_id
  role    = "roles/aiplatform.user"
  member  = local.eval_member
}

# Ground truth: run a query job, read ONLY the team dataset.
resource "google_project_iam_member" "eval_bq_jobs" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = local.eval_member
}

resource "google_bigquery_dataset_iam_member" "eval_reads_team_data" {
  project    = var.project_id
  dataset_id = google_bigquery_dataset.sales.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = local.eval_member
}

# The tenant's pipeline (running as the deployer) borrows this identity for the eval step only.
resource "google_service_account_iam_member" "deployer_impersonates_eval" {
  service_account_id = google_service_account.eval.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = local.deployer_member
}
