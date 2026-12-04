# SERVICE : Terraform outputs
# LAYER   : Deployment
# WHY     : Values later phases need. Print them with `terraform output`.

output "platform_project_id" {
  value = var.platform_project_id
}

output "platform_project_number" {
  value = data.google_project.platform.number
}

output "team_a_project_id" {
  value = google_project.team_a.project_id
}

output "team_a_project_number" {
  value = google_project.team_a.number
}

output "tf_state_bucket" {
  value = google_storage_bucket.tf_state.name
}

output "ci_service_account_email" {
  value = google_service_account.ci_terraform.email
}
