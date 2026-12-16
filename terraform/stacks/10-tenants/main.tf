# SERVICE : IAM + BigQuery, via the reusable tenant module
# LAYER   : Security / governance
# WHY     : Onboarding a tenant is one block. Team B later = copy this block,
#           new project, new name. That's the "reusable framework" in the JD.

module "team_a" {
  source = "../../modules/tenant"

  project_id = var.team_a_project_id
  tenant     = "team-a"
  # Phase 5a: one identity + one gateway-key secret per agent.
  # Phase 7b: the CANDIDATE is a separate agent (own identity, own key = own quota and analytics),
  # deployed from the same source by the PR pipeline and evaluated before any release.
  agents     = ["sales-analyst", "sales-analyst-candidate"]
  labels     = { env = "poc", managed-by = "terraform" }
}

output "team_a_agent_sa" {
  value = module.team_a.agent_service_account_email
}

output "team_a_dataset" {
  value = "${var.team_a_project_id}.${module.team_a.dataset_id}"
}

output "team_a_agents" {
  value = module.team_a.agent_service_accounts
}

output "team_a_deployer" {
  value = module.team_a.deployer_service_account_email
}

output "team_a_eval" {
  value = module.team_a.eval_service_account_email
}
