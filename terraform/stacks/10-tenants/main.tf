# SERVICE : IAM + BigQuery, via the reusable tenant module
# LAYER   : Security / governance
# WHY     : Onboarding a tenant is one block. Team B later = copy this block,
#           new project, new name. That's the "reusable framework" in the JD.

module "team_a" {
  source = "../../modules/tenant"

  project_id = var.team_a_project_id
  tenant     = "team-a"
  agents     = ["sales-analyst"] # Phase 5a: one identity + one gateway-key secret per agent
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
