# SERVICE : Service Usage + IAM
# LAYER   : Gateway — identity the gateway uses to call Gemini and Model Armor
# WHY     : Tenants never get Gemini IAM roles. They get an API KEY to the gateway;
#           the gateway itself calls Gemini as THIS service account. One place to
#           audit "who called the model" (the gateway) and "for whom" (Apigee analytics).

resource "google_project_service" "gateway" {
  for_each = toset([
    "apigee.googleapis.com",
    "aiplatform.googleapis.com", # Gemini Enterprise Agent Platform (the API keeps its old name)
    "modelarmor.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}

resource "google_service_account" "apigee_runtime" {
  account_id   = "sa-apigee-runtime"
  display_name = "Apigee llm-gateway: calls Gemini + Model Armor"
}

resource "google_project_iam_member" "apigee_runtime" {
  for_each = toset([
    "roles/aiplatform.user", # call Gemini models
    "roles/modelarmor.user", # call sanitizeUserPrompt / sanitizeModelResponse
    "roles/logging.logWriter", # Phase 8: MessageLogging writes one usage line per request (ADR-015)
  ])

  project = var.platform_project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.apigee_runtime.email}"
}

# Apigee's own service agent mints the access tokens for sa-apigee-runtime at runtime.
resource "google_service_account_iam_member" "apigee_agent_token_creator" {
  service_account_id = google_service_account.apigee_runtime.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:service-${data.google_project.platform.number}@gcp-sa-apigee.iam.gserviceaccount.com"

  depends_on = [google_apigee_organization.org] # the agent exists once the org does
}
