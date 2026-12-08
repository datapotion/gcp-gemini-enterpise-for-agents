# SERVICE : Service Usage (APIs) in the platform project
# LAYER   : Foundation
# WHY     : Proves the pipeline works end to end with a small, useful change:
#           switch on the APIs later phases need in the shared platform project.
#           Runs as sa-cloudbuild-terraform, which holds serviceUsageAdmin here.

variable "platform_project_id" {
  type = string
}

variable "region" {
  type = string
}

provider "google" {
  project = var.platform_project_id
  region  = var.region
  # No user_project_override here: Cloud Build calls GCP as a SERVICE ACCOUNT,
  # and service accounts don't need a separate quota project (bootstrap did,
  # because you ran it with your user login).
}

locals {
  platform_services = [
    "artifactregistry.googleapis.com", # container images for Cloud Run / GKE (Phase 5)
    "cloudtrace.googleapis.com",
  ]
}

resource "google_project_service" "this" {
  for_each = toset(local.platform_services)

  service            = each.value
  disable_on_destroy = false
}
