# SERVICE : Cloud Build (2nd-gen repository link + triggers)
# LAYER   : Deployment
# WHY     : From here on, infrastructure changes flow  git -> PR -> plan -> merge -> apply.
#           The pipeline can't create itself, so its triggers live in bootstrap
#           (applied once by a human). Everything under terraform/stacks/ is then
#           applied by Cloud Build, running as sa-cloudbuild-terraform.
#
# PREREQUISITE (manual, one-time, console): a 2nd-gen GitHub *connection* named
# var.github_connection_name in var.region. It needs a browser OAuth handshake with
# GitHub, which Terraform can't do for you. See docs/phases/phase-0b-cloud-build.md.

locals {
  connection_id = "projects/${var.platform_project_id}/locations/${var.region}/connections/${var.github_connection_name}"

  # Values every pipeline run needs; passed to the build as substitutions.
  ci_substitutions = {
    _STATE_BUCKET        = google_storage_bucket.tf_state.name
    _PLATFORM_PROJECT_ID = var.platform_project_id
    _TEAM_A_PROJECT_ID   = google_project.team_a.project_id
    _REGION              = var.region
  }

  # Only changes to infrastructure code start a build — doc edits don't.
  ci_included_files = ["terraform/stacks/**", "terraform/modules/**", "cloudbuild/**"]
}

# Links ONE GitHub repo (through the connection) into Cloud Build.
resource "google_cloudbuildv2_repository" "platform_repo" {
  project           = var.platform_project_id
  location          = var.region
  name              = "agent-platform"
  parent_connection = local.connection_id
  remote_uri        = var.github_repo_uri

  depends_on = [google_project_service.platform]
}

# Trigger 1 — on every pull request to master: init + validate + plan. Changes nothing.
resource "google_cloudbuild_trigger" "tf_plan" {
  project         = var.platform_project_id
  location        = var.region
  name            = "terraform-plan-on-pr"
  description     = "Plan all terraform/stacks on pull requests to master"
  service_account = google_service_account.ci_terraform.id
  filename        = "cloudbuild/terraform-plan.yaml"
  included_files  = local.ci_included_files
  substitutions   = local.ci_substitutions

  repository_event_config {
    repository = google_cloudbuildv2_repository.platform_repo.id
    pull_request {
      branch = "^master$"
      # SECURITY: a PR from someone else's fork would otherwise run code of THEIR
      # choosing as our powerful CI service account. Outsiders' PRs only build
      # after an owner comments "/gcbrun".
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
    }
  }
}

# Trigger 2 — on push (i.e. merge) to master: plan + apply, after a manual approval.
resource "google_cloudbuild_trigger" "tf_apply" {
  project         = var.platform_project_id
  location        = var.region
  name            = "terraform-apply-on-merge"
  description     = "Apply all terraform/stacks when master changes (needs approval)"
  service_account = google_service_account.ci_terraform.id
  filename        = "cloudbuild/terraform-apply.yaml"
  included_files  = local.ci_included_files
  substitutions   = local.ci_substitutions

  repository_event_config {
    repository = google_cloudbuildv2_repository.platform_repo.id
    push {
      branch = "^master$"
    }
  }

  # GOVERNANCE: the build waits in Cloud Build -> History until someone with
  # roles/cloudbuild.builds.approver clicks Approve. A human gate before prod changes.
  approval_config {
    approval_required = true
  }
}
