# SERVICE : Cloud Build (triggers) + IAM (cross-project service account use)
# LAYER   : Deployment — the agent release pipeline (Phase 7b, ADR-013)
# WHY     : The same PR -> check -> merge -> approved release pattern as Terraform (cicd.tf),
#           for an AGENT:
#             PR touching the agent  -> deploy a CANDIDATE agent, run the eval gate on it.
#                                       The build's exit code is the PR check: red = don't merge.
#             merge to master        -> after a human approval, deploy the PROD agent.
#           Both run as TEAM-A's deploy identity (sa-deploy-team-a), not a platform identity:
#           the pipeline can only do what team-a may do (ADR-010). The platform provides the
#           template, the eval runner and the identities; team-a owns the agent, its golden data
#           and its release approvals.
#
#           POC compromise: the triggers live in the PLATFORM project, because that is where our
#           only GitHub connection is. In production each tenant has its own CI project/connection
#           and uses a pipeline template the platform publishes.
#           Applied by a human (bootstrap): pipelines don't create their own triggers or grant
#           themselves the right to run as an identity.

locals {
  team_a_deployer_email = "sa-deploy-team-a@${google_project.team_a.project_id}.iam.gserviceaccount.com"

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

# Cross-project: the build runs in the PLATFORM project but as a TEAM-A service account.
# Cloud Build's service agent (of the project where builds run) must be allowed to mint tokens for
# it. (No organisation here, so the org policy iam.disableCrossProjectServiceAccountUsage, which
# would forbid this, isn't enforced.)
resource "google_service_account_iam_member" "cloudbuild_runs_as_team_a_deployer" {
  service_account_id = "projects/${google_project.team_a.project_id}/serviceAccounts/${local.team_a_deployer_email}"
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:service-${data.google_project.platform.number}@gcp-sa-cloudbuild.iam.gserviceaccount.com"
}

# The build's logs are written in the project where it runs.
resource "google_project_iam_member" "team_a_deployer_writes_build_logs" {
  project = var.platform_project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${local.team_a_deployer_email}"
}

# Trigger 3 — on every PR to master that touches the agent: candidate + eval gate.
resource "google_cloudbuild_trigger" "agent_eval" {
  project         = var.platform_project_id
  location        = var.region
  name            = "agent-sales-analyst-eval-on-pr"
  description     = "Deploy sales-analyst-candidate and run the eval gate on PRs"
  service_account = "projects/${google_project.team_a.project_id}/serviceAccounts/${local.team_a_deployer_email}"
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

  depends_on = [
    google_service_account_iam_member.cloudbuild_runs_as_team_a_deployer,
    google_project_iam_member.team_a_deployer_writes_build_logs,
  ]
}

# Trigger 4 — on merge to master: release the prod agent, after a human approval.
resource "google_cloudbuild_trigger" "agent_release" {
  project         = var.platform_project_id
  location        = var.region
  name            = "agent-sales-analyst-release-on-merge"
  description     = "Deploy the prod sales-analyst when master changes (needs approval)"
  service_account = "projects/${google_project.team_a.project_id}/serviceAccounts/${local.team_a_deployer_email}"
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

  depends_on = [
    google_service_account_iam_member.cloudbuild_runs_as_team_a_deployer,
    google_project_iam_member.team_a_deployer_writes_build_logs,
  ]
}
