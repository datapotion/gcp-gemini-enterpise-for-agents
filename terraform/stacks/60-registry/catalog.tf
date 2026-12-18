# SERVICE : Agent Registry — Service entries (google_agent_registry_service)
# LAYER   : Governance — the central catalog's contents
# WHY     : One block per thing the platform vouches for. A Service is the WRITABLE resource;
#           the registry turns it into a read-only Agent, MCP server or Endpoint for discovery,
#           depending on which *_spec block is set.
#
#           Manual entries do not follow the real resource. If the agent is deleted, or the
#           gateway moves, the entry still says the old thing until someone changes this file.
#           The registry checks nothing: it is metadata, not a health check (runbook break-it 1).

locals {
  # The prod agent's Agent Runtime ID (the number at the end of its resource name). It stays the
  # same across releases: the deploy script UPDATES the agent with this display name in place.
  # Find it with the command in runbook 6a, step 2, and replace SET-ME before opening the PR.
  sales_analyst_engine_id = "6717568269600948224"

  agent_runtime_api = "https://${var.region}-aiplatform.googleapis.com/v1"
}

# ---- Endpoint: the LLM gateway ---------------------------------------------------------------
# An ENDPOINT is a non-agent API that agents call. Registering the gateway answers the first
# question a new team asks: "where do I send model calls?" The URL only resolves inside the
# platform's private DNS (llm.platform.internal, Phase 4-5): the catalog says WHERE, the network
# and the gateway key decide WHO gets through.
resource "google_agent_registry_service" "llm_gateway" {
  project      = var.platform_project_id
  location     = var.region
  service_id   = "llm-gateway"
  display_name = "LLM gateway (OpenAI-compatible)"
  description  = <<-EOT
    Platform LLM gateway (Apigee proxy llm-gateway). OpenAI-compatible chat completions at
    /chat/completions, Bearer key per agent (Secret Manager llm-gateway-key-<agent>), quota per
    app, Model Armor on prompt and response, model pinned by the platform. Private: reachable
    from tenant networks only. Owner: platform team. ADR-007, ADR-008.
  EOT

  interfaces {
    url              = "https://llm.platform.internal/v1/llm"
    protocol_binding = "HTTP_JSON"
  }

  endpoint_spec {
    type = "NO_SPEC"
  }

  depends_on = [google_project_service.agent_registry]
}

# ---- Agent: team-a's sales analyst ------------------------------------------------------------
# NO_SPEC: a plain REST agent. The registry stores the URL and the text below, nothing more. An A2A
# agent (agent card) would add skills that other agents can search; deferred (ADR-014).
resource "google_agent_registry_service" "team_a_sales_analyst" {
  project      = var.platform_project_id
  location     = var.region
  service_id   = "team-a-sales-analyst"
  display_name = "Team A sales analyst"
  description  = <<-EOT
    Answers questions about team A's orders by status (counts, totals, largest status), using the
    orders_by_status view in team-a's BigQuery dataset. Declines anything else. Runs on Agent Runtime in
    ${var.team_a_project_id} as agt-sales-analyst; model calls via llm-gateway. Released through
    the eval gate (ADR-013). Owner: team-a. Callers need aiplatform.reasoningEngines.query on it.
  EOT

  interfaces {
    url              = "${local.agent_runtime_api}/projects/${var.team_a_project_id}/locations/${var.region}/reasoningEngines/${local.sales_analyst_engine_id}:streamQuery"
    protocol_binding = "HTTP_JSON"
  }

  agent_spec {
    type = "NO_SPEC"
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[0-9]+$", local.sales_analyst_engine_id))
      error_message = "Set local.sales_analyst_engine_id in catalog.tf to the prod agent's numeric ID (runbook 6a, step 2)."
    }
  }

  depends_on = [google_project_service.agent_registry]
}

output "catalog_entries" {
  value = {
    llm_gateway          = google_agent_registry_service.llm_gateway.registry_resource
    team_a_sales_analyst = google_agent_registry_service.team_a_sales_analyst.registry_resource
  }
}
