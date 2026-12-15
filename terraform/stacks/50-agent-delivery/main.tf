# SERVICE : Artifact Registry (platform) + Cloud Run API (team-a)
# LAYER   : Deployment — build once, run in tenant projects
# WHY     : ONE registry owned by the platform, images pulled by tenant runtimes.
#             push: only sa-cloudbuild-agents (the image builder, from bootstrap)
#             pull: the tenant's Cloud Run service agent (at revision start)
#                   + the tenant deployer (digest lookup at deploy time)
#           Nobody pushes images by hand, and a tenant can't overwrite another tenant's images.
#           Phase 6 (registries) builds on this repo.

resource "google_artifact_registry_repository" "agents" {
  project       = var.platform_project_id
  location      = var.region
  repository_id = "agents"
  format        = "DOCKER"
  description   = "Agent container images, built by Cloud Build (scripts/agent-build.sh)"
  labels        = { env = "poc", managed-by = "terraform", team = "platform" }
}

resource "google_artifact_registry_repository_iam_member" "builder_pushes" {
  project    = var.platform_project_id
  location   = var.region
  repository = google_artifact_registry_repository.agents.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:sa-cloudbuild-agents@${var.platform_project_id}.iam.gserviceaccount.com"
}

# Cloud Run in team-a needs its API on, and its SERVICE AGENT (a Google-managed identity, created
# when the API is first enabled) pulls images when a revision starts — not the agent's own SA.
resource "google_project_service" "team_a_run" {
  project            = var.team_a_project_id
  service            = "run.googleapis.com"
  disable_on_destroy = false
}

resource "google_artifact_registry_repository_iam_member" "team_a_run_pulls" {
  project    = var.platform_project_id
  location   = var.region
  repository = google_artifact_registry_repository.agents.name
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:service-${data.google_project.team_a.number}@serverless-robot-prod.iam.gserviceaccount.com"

  # GOTCHA: the service agent appears shortly AFTER the API is enabled. If this fails with
  # "service account ... does not exist", retry the build: the second apply succeeds.
  depends_on = [google_project_service.team_a_run]
}

# The tenant DEPLOYER also needs read. At deploy time Cloud Run resolves the image tag to a digest
# with the CALLER's credentials (here: sa-deploy-team-a), before the service agent ever pulls.
# Without this: "Permission artifactregistry.repositories.downloadArtifacts denied" on gcloud run deploy.
# Read only: the tenant can deploy any image in the repo but can never push or overwrite one.
resource "google_artifact_registry_repository_iam_member" "team_a_deployer_reads" {
  project    = var.platform_project_id
  location   = var.region
  repository = google_artifact_registry_repository.agents.name
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:sa-deploy-team-a@${var.team_a_project_id}.iam.gserviceaccount.com"
}

output "agents_repository" {
  value = "${var.region}-docker.pkg.dev/${var.platform_project_id}/${google_artifact_registry_repository.agents.repository_id}"
}

# ---- Phase 5b: Agent Runtime in team-a (ADR-011) --------------------------------------------------
# Agent Platform's SERVICE AGENT in team-a (service-<number>@gcp-sa-aiplatform...) is the Google
# identity that plugs each agent's PSC interface into our network attachment. It is created
# lazily; this resource makes Google create it now, so the grants below don't fail on a missing SA.
resource "google_project_service_identity" "team_a_aiplatform" {
  provider = google-beta
  project  = var.team_a_project_id
  service  = "aiplatform.googleapis.com"
}

# The docs' simple answer is roles/compute.networkAdmin on the project: it could also change
# firewall rules, routes and subnets. This custom role holds only the 3 permissions the docs list
# for the attachment: read it, accept a producer on it, follow the operation.
resource "google_project_iam_custom_role" "team_a_network_attachment_user" {
  project     = var.team_a_project_id
  role_id     = "networkAttachmentUpdater"
  title       = "Network attachment updater"
  description = "Lets Agent Platform plug PSC interfaces into network attachments. Nothing else."
  permissions = [
    "compute.networkAttachments.get",
    "compute.networkAttachments.update",
    "compute.regionOperations.get",
  ]
}

resource "google_project_iam_member" "team_a_aiplatform_attachment" {
  project = var.team_a_project_id
  role    = google_project_iam_custom_role.team_a_network_attachment_user.id
  member  = "serviceAccount:${google_project_service_identity.team_a_aiplatform.email}"
}

# DNS PEERING: the agent asks OUR private zone platform.internal for llm.platform.internal.
# Without it the name doesn't resolve inside Google's project, even though the route exists.
resource "google_project_iam_member" "team_a_aiplatform_dns_peer" {
  project = var.team_a_project_id
  role    = "roles/dns.peer"
  member  = "serviceAccount:${google_project_service_identity.team_a_aiplatform.email}"
}
