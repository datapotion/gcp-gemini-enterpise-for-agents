# SERVICE : Terraform input variables
# LAYER   : Deployment
# WHY     : Everything account-specific is a variable, so the same code is reusable
#           for another "client" — that is what makes it a reference architecture.

variable "platform_project_id" {
  description = "The project created by scripts/00-seed.sh. Hosts shared platform pieces (state, CI, later the gateway)."
  type        = string
}

variable "team_a_project_id" {
  description = "Project ID for tenant team A (globally unique). Terraform creates it."
  type        = string
}

variable "billing_account_id" {
  description = "Billing account, format XXXXXX-XXXXXX-XXXXXX (gcloud billing accounts list)."
  type        = string
}

variable "region" {
  description = "Default region. us-central1 has the widest Agent Platform / Apigee feature availability."
  type        = string
  default     = "us-central1"
}

variable "budget_amount" {
  description = "Monthly budget alert amount, in YOUR billing account's currency (e.g. 50 USD or 4000 INR). Alerts only — it does not stop spending."
  type        = number
  default     = 50
}

variable "github_repo_uri" {
  description = "HTTPS clone URL of the platform repo, e.g. https://github.com/<owner>/<repo>.git"
  type        = string
}

variable "github_connection_name" {
  description = "Name of the 2nd-gen Cloud Build GitHub connection created in the console (Phase 0b)."
  type        = string
  default     = "github"
}

variable "labels" {
  description = "Labels put on every resource that supports them. Labels flow into the billing export = cost per team later."
  type        = map(string)
  default = {
    env        = "poc"
    managed-by = "terraform"
  }
}

variable "team_a_budget_amount" {
  description = "Phase 8: monthly budget alert for team-a's project only, in the billing account's currency. Alerts only."
  type        = number
  default     = 400
}
