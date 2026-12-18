# SERVICE : Agent Registry (Gemini Enterprise Agent Platform) + IAM
# LAYER   : Governance — discovery: "which agents and endpoints exist, and where?"
# WHY     : Two kinds of catalog (ADR-014):
#             LOCAL   each tenant project has its own registry. Agent Runtime agents there are
#                     registered automatically (API enabled by modules/tenant). Only that project
#                     sees them.
#             CENTRAL the PLATFORM project's registry (this stack): the catalog everyone reads.
#                     Seeing other projects' agents automatically needs a "management boundary"
#                     on a folder or organisation. We have no organisation (ADR-001), so the
#                     platform registers entries BY HAND, as code (catalog.tf).
#           Who may do what:
#             write: only the Terraform pipeline (agentregistry.editor, granted in bootstrap)
#             read:  tenant identities that need discovery (viewer, below)
#           Cost: catalog entries and searches are free. Do NOT register standalone SKILLS: from
#           2027-01-01 skill scanning is billed per token.

resource "google_project_service" "agent_registry" {
  project            = var.platform_project_id
  service            = "agentregistry.googleapis.com"
  disable_on_destroy = false
}

# Team-a's deployer (its CI and its people, by impersonation) may READ the central catalog: find
# the gateway's address, see which agents are registered. It cannot add or change entries: those
# come through a PR to this stack, reviewed by the platform.
# GOTCHA: viewer on the PROJECT means every entry in the catalog, including other tenants' entries.
# That is the point of a catalog; anything secret does not belong in a description or URL.
resource "google_project_iam_member" "team_a_deployer_reads_catalog" {
  project = var.platform_project_id
  role    = "roles/agentregistry.viewer"
  member  = "serviceAccount:sa-deploy-team-a@${var.team_a_project_id}.iam.gserviceaccount.com"

  depends_on = [google_project_service.agent_registry]
}
