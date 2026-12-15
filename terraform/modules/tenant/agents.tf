# SERVICE : IAM (one service account per agent) + Secret Manager (one secret per agent)
# LAYER   : Security / governance — agent identity
# WHY     : One identity per TEAM (sa-agent-<tenant>, main.tf) was enough to prove isolation in
#           Phase 1. Real teams run several agents, and each should be separately:
#             - permissioned (an HR agent and a sales agent don't need the same data),
#             - audited (logs say WHICH agent did it),
#             - revocable (disable one agent without stopping the others).
#           So every name in var.agents gets its own service account and its own secret.
#
#           The secret holds that agent's LLM GATEWAY KEY. Terraform creates the empty secret
#           and decides who may read it; the key itself is added by scripts/apigee-onboard-team.sh.
#           That keeps the key out of Terraform state (state files are readable by whoever can
#           read the state bucket).

locals {
  agent_members = {
    for a in var.agents : a => "serviceAccount:${google_service_account.agents[a].email}"
  }
}

resource "google_service_account" "agents" {
  for_each = toset(var.agents)

  project      = var.project_id
  account_id   = "agt-${each.value}"
  display_name = "Agent ${each.value} (${var.tenant})"
}

# Same minimal rights as the team identity: telemetry, run BigQuery jobs, read ONLY the team dataset.
resource "google_project_iam_member" "agents_telemetry" {
  for_each = local.agent_members

  project = var.project_id
  role    = google_project_iam_custom_role.agent_telemetry.id
  member  = each.value
}

resource "google_project_iam_member" "agents_bq_jobs" {
  for_each = local.agent_members

  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = each.value
}

resource "google_bigquery_dataset_iam_member" "agents_read_team_data" {
  for_each = local.agent_members

  project    = var.project_id
  dataset_id = google_bigquery_dataset.sales.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = each.value
}

# The agent's gateway key. Empty until onboarding adds a version.
resource "google_secret_manager_secret" "gateway_key" {
  for_each = toset(var.agents)

  project   = var.project_id
  secret_id = "llm-gateway-key-${each.value}"
  labels    = merge(var.labels, { team = var.tenant, agent = each.value })

  replication {
    auto {}
  }

  depends_on = [google_project_service.this]
}

# Only THIS agent can read THIS secret: granted on the secret, not on the project.
resource "google_secret_manager_secret_iam_member" "agent_reads_own_key" {
  for_each = local.agent_members

  project   = var.project_id
  secret_id = google_secret_manager_secret.gateway_key[each.key].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = each.value
}

# Phase 5b: on Agent Runtime the agent stores its conversations in MANAGED SESSIONS, calling the
# Sessions API as itself. It needs TWO roles (found by the first 5b run):
#   sessionEditor = WRITE only: sessions.create/update/delete, sessionEvents.append
#   sessionViewer = READ: create_session reads the new session back right away, so without it the
#                   very first call failed with "aiplatform.sessions.get denied" (after creating it!)
# Neither carries model permissions, so the gateway stays the agent's only path to a model.
# Granted on the project: every agent of this tenant can read every session in it. Per-agent or
# per-user scoping needs IAM Conditions on aiplatform.googleapis.com/sessionUserId (not in the POC).
resource "google_project_iam_member" "agents_sessions" {
  for_each = local.agent_members

  project = var.project_id
  role    = "roles/aiplatform.sessionEditor"
  member  = each.value
}

resource "google_project_iam_member" "agents_sessions_read" {
  for_each = local.agent_members

  project = var.project_id
  role    = "roles/aiplatform.sessionViewer"
  member  = each.value
}

# Phase 5b, memory: the agent reads and writes ITS user's long-term memories in Agent Runtime's
# built-in Memory Bank. memoryUser = get/list/retrieve + create/update/delete/generate memories.
# (aiplatform.user would NOT be enough for memories, and would add model access.)
# Note what this does NOT cover: Memory Bank extracts memories with its own Gemini model on Google's
# side, outside our gateway (ADR-011).
resource "google_project_iam_member" "agents_memories" {
  for_each = local.agent_members

  project = var.project_id
  role    = "roles/aiplatform.memoryUser"
  member  = each.value
}
