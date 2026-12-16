# SERVICE : Terraform module outputs
# LAYER   : Reusable building block
# WHY     : Later stacks (gateway, runtimes) need the agent identity and dataset.

output "agent_service_account_email" {
  value = google_service_account.agent.email
}

output "dataset_id" {
  value = google_bigquery_dataset.sales.dataset_id
}

output "custom_role_id" {
  value = google_project_iam_custom_role.agent_telemetry.id
}

output "agent_service_accounts" {
  description = "agent name => service account email"
  value       = { for a, sa in google_service_account.agents : a => sa.email }
}

output "agent_gateway_key_secrets" {
  description = "agent name => Secret Manager secret ID holding its gateway key"
  value       = { for a, s in google_secret_manager_secret.gateway_key : a => s.secret_id }
}

output "deployer_service_account_email" {
  description = "The tenant team's deploy identity (its CI/CD pipeline runs as this)"
  value       = google_service_account.deployer.email
}

output "eval_service_account_email" {
  description = "The tenant's eval identity (release gate: calls agents, reads truth, runs the judge)"
  value       = google_service_account.eval.email
}
