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
