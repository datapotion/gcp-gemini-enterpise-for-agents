# SERVICE : Cloud Build identity + Cloud Storage (build source staging)
# LAYER   : Deployment — how agent container images get built
# WHY     : Agent images are built by Cloud Build, never on a laptop (scripts/agent-build.sh).
#           They get their OWN build identity, separate from sa-cloudbuild-terraform:
#             - the Terraform identity can change IAM and infrastructure;
#             - the image builder can only read its source and push images.
#           A compromised Dockerfile then can't touch infrastructure. Applied by a human (bootstrap)
#           for the same reason as the CI roles: pipelines don't create their own identities.

resource "google_service_account" "build_agents" {
  project      = var.platform_project_id
  account_id   = "sa-cloudbuild-agents"
  display_name = "Cloud Build - builds agent container images"
}

# `gcloud builds submit` uploads the source folder here; the build reads it from here.
resource "google_storage_bucket" "agent_builds" {
  project                     = var.platform_project_id
  name                        = "${var.platform_project_id}-agent-builds"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true # only temporary source archives live here

  lifecycle_rule {
    condition {
      age = 7
    }
    action {
      type = "Delete"
    }
  }

  labels = merge(var.labels, { team = "platform" })
}

resource "google_storage_bucket_iam_member" "build_agents_reads_source" {
  bucket = google_storage_bucket.agent_builds.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.build_agents.email}"
}

resource "google_project_iam_member" "build_agents_log_writer" {
  project = var.platform_project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.build_agents.email}"
}

# Push rights are granted on the Artifact Registry repo itself, in stacks/50-agent-delivery.
