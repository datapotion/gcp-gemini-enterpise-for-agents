# SERVICE : IAM (service accounts + role bindings)
# LAYER   : Security / governance
# WHY     : From Phase 0b on, Cloud Build — not you — runs Terraform. It runs as
#           this service account (a non-human identity). It gets only the roles
#           the current phase needs; each later phase adds roles in code, so the
#           permission history is reviewable in git. That is "least privilege".

resource "google_service_account" "ci_terraform" {
  project      = var.platform_project_id
  account_id   = "sa-cloudbuild-terraform"
  display_name = "Cloud Build - runs Terraform for the platform"
}

locals {
  ci_member = "serviceAccount:${google_service_account.ci_terraform.email}"

  # Roles on BOTH projects, enough to manage APIs, service accounts and IAM.
  # NOTE (interview point): projectIamAdmin is powerful — whoever holds it can
  # grant themselves more. That is why the CI identity is tightly controlled and
  # only the pipeline (not people) can run as it.
  ci_project_roles = [
    "roles/serviceusage.serviceUsageAdmin",
    "roles/iam.serviceAccountAdmin",
    "roles/resourcemanager.projectIamAdmin",
  ]

  # Short static keys ("platform", "team_a") keep for_each keys known at plan
  # time; the values point at the real projects (team_a waits for its creation).
  ci_projects = {
    platform = var.platform_project_id
    team_a   = google_project.team_a.project_id
  }

  ci_bindings = {
    for pair in setproduct(keys(local.ci_projects), local.ci_project_roles) :
    "${pair[0]}|${pair[1]}" => { project = local.ci_projects[pair[0]], role = pair[1] }
  }
}

resource "google_project_iam_member" "ci_roles" {
  for_each = local.ci_bindings

  project = each.value.project
  role    = each.value.role
  member  = local.ci_member
}

# Cloud Build writes build logs; with a custom service account it needs this.
resource "google_project_iam_member" "ci_log_writer" {
  project = var.platform_project_id
  role    = "roles/logging.logWriter"
  member  = local.ci_member
}

# Read/write the state files — on the state bucket ONLY, not all of storage.
resource "google_storage_bucket_iam_member" "ci_state_access" {
  bucket = google_storage_bucket.tf_state.name
  role   = "roles/storage.objectAdmin"
  member = local.ci_member
}
