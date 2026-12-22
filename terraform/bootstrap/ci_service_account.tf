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

# Phase-scoped extras: each phase adds only what its stacks need, and says why.
# These are applied by a HUMAN (bootstrap), never by the pipeline itself:
# the pipeline must not be the one deciding to raise its own permissions.
locals {
  ci_extra_bindings = {
    # Phase 1: create custom IAM roles in tenant projects (modules/tenant)
    "team_a|roles/iam.roleAdmin" = {
      project = google_project.team_a.project_id
      role    = "roles/iam.roleAdmin"
    }
    # Phase 1: create BigQuery datasets/views and set dataset-level IAM
    "team_a|roles/bigquery.dataOwner" = {
      project = google_project.team_a.project_id
      role    = "roles/bigquery.dataOwner"
    }
    "platform|roles/bigquery.dataOwner" = {
      project = var.platform_project_id
      role    = "roles/bigquery.dataOwner"
    }
    # Phase 2: VPCs, subnets, peering (networkAdmin) and firewall rules (securityAdmin)
    "platform|roles/compute.networkAdmin" = {
      project = var.platform_project_id
      role    = "roles/compute.networkAdmin"
    }
    "team_a|roles/compute.networkAdmin" = {
      project = google_project.team_a.project_id
      role    = "roles/compute.networkAdmin"
    }
    "platform|roles/compute.securityAdmin" = {
      project = var.platform_project_id
      role    = "roles/compute.securityAdmin"
    }
    "team_a|roles/compute.securityAdmin" = {
      project = google_project.team_a.project_id
      role    = "roles/compute.securityAdmin"
    }
    # Phase 3: private DNS zone that points googleapis.com at the restricted VIP
    "team_a|roles/dns.admin" = {
      project = google_project.team_a.project_id
      role    = "roles/dns.admin"
    }
    # Phase 4: Apigee org/instance/environments, Model Armor templates
    "platform|roles/apigee.admin" = {
      project = var.platform_project_id
      role    = "roles/apigee.admin"
    }
    "platform|roles/modelarmor.admin" = {
      project = var.platform_project_id
      role    = "roles/modelarmor.admin"
    }
    # Phase 5a: Artifact Registry repo for agent images (stacks/50-agent-delivery)
    "platform|roles/artifactregistry.admin" = {
      project = var.platform_project_id
      role    = "roles/artifactregistry.admin"
    }
    # Phase 5a: one Secret Manager secret per agent for its gateway key (modules/tenant).
    # Terraform creates the empty secret; the key itself is added by a script, never by Terraform.
    "team_a|roles/secretmanager.admin" = {
      project = google_project.team_a.project_id
      role    = "roles/secretmanager.admin"
    }
    # Phase 6a: register agents and endpoints in the central catalog (stacks/60-registry, ADR-014).
    # Editor, not admin: create/update/delete entries; no bindings, no skill IAM policies.
    "platform|roles/agentregistry.editor" = {
      project = var.platform_project_id
      role    = "roles/agentregistry.editor"
    }
    # Phase 8: log sink to BigQuery and log-based metrics (stacks/80-observability, ADR-015).
    "platform|roles/logging.configWriter" = {
      project = var.platform_project_id
      role    = "roles/logging.configWriter"
    }
    # Phase 8: dashboards and alert policies (stacks/80-observability).
    "platform|roles/monitoring.editor" = {
      project = var.platform_project_id
      role    = "roles/monitoring.editor"
    }
  }
}

resource "google_project_iam_member" "ci_roles" {
  for_each = merge(local.ci_bindings, local.ci_extra_bindings)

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
