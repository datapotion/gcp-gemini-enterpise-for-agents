# SERVICE : IAM (service account, custom role, bindings) + BigQuery (dataset, view, dataset IAM)
# LAYER   : Security / governance — per-tenant identity and data access
# WHY     : Every tenant team gets the same, minimal setup:
#             - ONE identity its agent runs as (no keys; humans impersonate it to test)
#             - a custom role with only the telemetry permissions an agent needs
#             - its own BigQuery dataset, readable ONLY by its own agent
#           Later phases attach this identity to Agent Runtime / Cloud Run / GKE.
#           Phase 5a: agents.tf adds ONE identity + ONE secret PER AGENT (var.agents).

locals {
  dataset_prefix = replace(var.tenant, "-", "_") # BigQuery IDs can't contain dashes
  agent_member   = "serviceAccount:${google_service_account.agent.email}"
}

# ---- APIs the tenant needs ---------------------------------------------------
resource "google_project_service" "this" {
  for_each = toset([
    "bigquery.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "cloudtrace.googleapis.com",
    "secretmanager.googleapis.com", # Phase 5a: per-agent gateway keys
    "aiplatform.googleapis.com",    # Phase 5b: team-a's Agent Runtime agents are created in this project
                                    # (billing, IAM, sessions); Google runs their compute in its own project.
                                    # Enabling the API gives NOBODY model access: that still needs an IAM
                                    # role (agents have none).
    "telemetry.googleapis.com",     # Phase 8: Agent Runtime exports traces through the Telemetry API
    "agentregistry.googleapis.com", # Phase 6a: Agent Runtime agents in this project are registered automatically
                                    # in this project's own Agent Registry (local catalog, ADR-014).
  ])

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# ---- Identity: the agent's service account -------------------------------------
resource "google_service_account" "agent" {
  project      = var.project_id
  account_id   = "sa-agent-${var.tenant}"
  display_name = "Runtime identity of ${var.tenant}'s agent"
}

# ---- Custom role: exactly what an agent needs to emit telemetry ----------------
# Alternative was 3 predefined roles (logWriter, metricWriter, cloudtrace.agent),
# which together carry more than these 3 permissions.
# GOTCHA: deleting a custom role soft-deletes it for 7+ days; the same role_id
# can't be reused in that time (undelete it instead).
resource "google_project_iam_custom_role" "agent_telemetry" {
  project     = var.project_id
  role_id     = "agentTelemetryWriter"
  title       = "Agent telemetry writer"
  description = "Write logs, metrics and traces. Nothing else."
  permissions = [
    "logging.logEntries.create",
    "monitoring.timeSeries.create",
    "cloudtrace.traces.patch",
    # Phase 8: Agent Runtime sends traces through the Telemetry API (OTLP), not the Trace API.
    # Verify the name first (runbook 8a, step 0): a wrong permission fails the whole apply.
    "telemetry.traces.write",#checked this is the one
  ]

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "agent_telemetry" {
  project = var.project_id
  role    = google_project_iam_custom_role.agent_telemetry.id
  member  = local.agent_member
}

# ---- Data: BigQuery ---------------------------------------------------------
# BigQuery splits permission in two (you know this from data engineering):
#   1. RUN a query job  -> roles/bigquery.jobUser, on the project that PAYS
#   2. READ the data    -> roles/bigquery.dataViewer, on the DATASET
# The agent gets both, but data access only on its own dataset.

resource "google_project_iam_member" "agent_bq_jobs" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = local.agent_member
}

resource "google_bigquery_dataset" "sales" {
  project                    = var.project_id
  dataset_id                 = "${local.dataset_prefix}_sales"
  friendly_name              = "${var.tenant} sales"
  description                = "Tenant-owned data. Only ${var.tenant}'s agent can read it."
  location                   = var.bq_location
  delete_contents_on_destroy = true # POC only
  labels                     = merge(var.labels, { team = var.tenant })

  depends_on = [google_project_service.this]
}

# A VIEW over public data: no data loading needed, and still a real permission check.
resource "google_bigquery_table" "orders_by_status" {
  project             = var.project_id
  dataset_id          = google_bigquery_dataset.sales.dataset_id
  table_id            = "orders_by_status"
  deletion_protection = false # POC only

  view {
    use_legacy_sql = false
    query          = <<-SQL
      SELECT status, COUNT(*) AS orders
      FROM `bigquery-public-data.thelook_ecommerce.orders`
      GROUP BY status
    SQL
  }
}

# Dataset-level grant: the agent can read THIS dataset and nothing else.
resource "google_bigquery_dataset_iam_member" "agent_reads_own_data" {
  project    = var.project_id
  dataset_id = google_bigquery_dataset.sales.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = local.agent_member
}
