# SERVICE : Cloud Build (triggers) + IAM (CI identity, impersonation)
# LAYER   : Deployment — the agent release pipeline (Phase 7b, ADR-013)
# WHY     : The same PR -> check -> merge -> approved release pattern as Terraform (cicd.tf),
#           for an AGENT:
#             PR touching the agent  -> deploy a CANDIDATE agent, run the eval gate on it.
#                                       The build's exit code is the PR check: red = don't merge.
#             merge to master        -> after a human approval, deploy the PROD agent.
#
#           WHO the pipeline is (three identities, each doing one job):
#             sa-ci-team-a      (platform project) the build RUNS as this. It can do one thing:
#                               borrow (impersonate) team-a's two identities below.
#             sa-deploy-team-a  (team-a) borrowed by the deploy steps: changes agents, no models
#             sa-eval-team-a    (team-a) borrowed by the eval step: calls agents, BigQuery, judge
#           Everything that touches team-a's project is done AS a team-a identity, so the pipeline
#           can only do what team-a may do (ADR-010).
#
#           Why not run the build AS sa-deploy-team-a directly (the first version)? Cloud Build
#           only lets a trigger use a service account from ANOTHER project inside an organisation
#           (org policy iam.disableCrossProjectServiceAccountUsage). We have none (ADR-001): creating
#           the triggers failed with "user does not have impersonation permission on the trigger
#           service account". A same-project CI identity that impersonates works anywhere, and is
#           the common production shape too: the runner lives in the CI project and borrows a narrow
#           identity in each target project.
#
#           POC compromise: the CI identity and triggers live in the PLATFORM project (our only
#           GitHub connection). In production: the tenant's own CI project, a platform template.
#           Applied by a human (bootstrap): pipelines don't create their own identities or triggers.

locals {
  team_a_deployer_email = "sa-deploy-team-a@${google_project.team_a.project_id}.iam.gserviceaccount.com"
  team_a_eval_email     = "sa-eval-team-a@${google_project.team_a.project_id}.iam.gserviceaccount.com"

  # A change to the agent, its eval set, or the code that deploys and evaluates it starts a run.
  agent_ci_included_files = [
    "agents/sales-analyst/**",
    "scripts/agent_eval/**",
    "scripts/agent-eval.sh",
    "scripts/agentruntime_deploy.py",
    "scripts/agent-deploy-agentruntime.sh",
    "cloudbuild/agent-*.yaml",
  ]

  agent_ci_substitutions = {
    _TEAM_A_PROJECT_ID = google_project.team_a.project_id
    _REGION            = var.region
    _AGENT             = "sales-analyst"
  }
}

resource "google_service_account" "ci_team_a" {
  project      = var.platform_project_id
  account_id   = "sa-ci-team-a"
  display_name = "Cloud Build - team-a's agent pipeline (borrows team-a identities)"
}

locals {
  ci_team_a_member = "serviceAccount:${google_service_account.ci_team_a.email}"
}

# The build's logs (CLOUD_LOGGING_ONLY) are written in the project where it runs.
resource "google_project_iam_member" "ci_team_a_writes_build_logs" {
  project = var.platform_project_id
  role    = "roles/logging.logWriter"
  member  = local.ci_team_a_member
}

# Borrow team-a's identities: granted on each service account, not on the project, so the CI
# identity can't act as any other team-a account (agents, Terraform...).
resource "google_service_account_iam_member" "ci_team_a_borrows_deployer" {
  service_account_id = "projects/${google_project.team_a.project_id}/serviceAccounts/${local.team_a_deployer_email}"
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = local.ci_team_a_member
}

resource "google_service_account_iam_member" "ci_team_a_borrows_eval" {
  service_account_id = "projects/${google_project.team_a.project_id}/serviceAccounts/${local.team_a_eval_email}"
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = local.ci_team_a_member
}

# Trigger 3 — on every PR to master that touches the agent: candidate + eval gate.
resource "google_cloudbuild_trigger" "agent_eval" {
  project         = var.platform_project_id
  location        = var.region
  name            = "agent-sales-analyst-eval-on-pr"
  description     = "Deploy sales-analyst-candidate and run the eval gate on PRs"
  service_account = google_service_account.ci_team_a.id
  filename        = "cloudbuild/agent-eval.yaml"
  included_files  = local.agent_ci_included_files
  substitutions   = local.agent_ci_substitutions

  repository_event_config {
    repository = google_cloudbuildv2_repository.platform_repo.id
    pull_request {
      branch = "^master$"
      # Same protection as the Terraform plan trigger: a fork's PR would run ITS code as our
      # identity. Outsiders' PRs only build after an owner comments "/gcbrun".
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
    }
  }

  depends_on = [google_project_iam_member.ci_team_a_writes_build_logs]
}

# Trigger 4 — on merge to master: release the prod agent, after a human approval.
resource "google_cloudbuild_trigger" "agent_release" {
  project         = var.platform_project_id
  location        = var.region
  name            = "agent-sales-analyst-release-on-merge"
  description     = "Deploy the prod sales-analyst when master changes (needs approval)"
  service_account = google_service_account.ci_team_a.id
  filename        = "cloudbuild/agent-release.yaml"
  included_files  = local.agent_ci_included_files
  substitutions   = local.agent_ci_substitutions

  repository_event_config {
    repository = google_cloudbuildv2_repository.platform_repo.id
    push {
      branch = "^master$"
    }
  }

  # GOVERNANCE: team-a's release approver clicks Approve in Cloud Build -> History.
  approval_config {
    approval_required = true
  }

  depends_on = [google_project_iam_member.ci_team_a_writes_build_logs]
}
