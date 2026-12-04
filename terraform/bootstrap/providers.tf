# SERVICE : Terraform Google provider
# LAYER   : Deployment
# WHY     : Tells Terraform which credentials/project to use when calling GCP APIs.
#
# Credentials: in Cloud Shell, Terraform automatically uses YOUR logged-in user.
#
# user_project_override + billing_project:
#   Some APIs (Billing Budgets especially) refuse calls from a *user* login unless
#   the request names a "quota project" to charge the API usage to. Without these
#   two lines you get an error like "API requires a quota project". We point it at
#   the platform project.

provider "google" {
  region                = var.region
  billing_project       = var.platform_project_id
  user_project_override = true
}
