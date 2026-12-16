# SERVICE : Resource Manager (projects) + Service Usage (APIs)
# LAYER   : Foundation / landing zone
# WHY     : One project per team = hard boundary for IAM, quotas and billing.
#           In a real client org these would sit under folders
#           (platform/, team-a/, ...). A personal account has no org, so we use
#           projects only — see docs/adr/001-poc-without-org.md.

# The platform project already exists (seed script). We only *read* it here,
# to get its project number (some APIs want the number, not the ID).
data "google_project" "platform" {
  project_id = var.platform_project_id
}

# Tenant project for team A — created and owned by Terraform.
resource "google_project" "team_a" {
  project_id      = var.team_a_project_id
  name            = "Agent Platform - team-a"
  billing_account = var.billing_account_id

  # The "default" VPC network has broad firewall rules. Platform teams delete it
  # and build networks deliberately (Phase 2).
  auto_create_network = false

  # Provider v6+ blocks project deletion by default. POC: allow destroy.
  deletion_policy = "DELETE"

  labels = merge(var.labels, { team = "team-a" })
}

# APIs are OFF by default in a new project. Turning on only what you need is
# itself a security control (smaller attack surface).
locals {
  platform_apis = [
    "cloudbuild.googleapis.com",     # CI/CD (Phase 0b)
    "secretmanager.googleapis.com",  # Cloud Build's GitHub connection stores its token here
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "iamcredentials.googleapis.com", # Phase 7b: the agent pipeline borrows team-a identities (impersonation)
  ]
  team_a_apis = [
    "iam.googleapis.com",
    "serviceusage.googleapis.com",
    "cloudresourcemanager.googleapis.com",
  ]
}

resource "google_project_service" "platform" {
  for_each = toset(local.platform_apis)

  project            = var.platform_project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_project_service" "team_a" {
  for_each = toset(local.team_a_apis)

  project            = google_project.team_a.project_id
  service            = each.value
  disable_on_destroy = false
}
