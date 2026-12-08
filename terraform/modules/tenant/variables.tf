# SERVICE : Terraform module inputs
# LAYER   : Reusable building block ("reference architecture" piece)
# WHY     : Onboarding a new team = one `module "team_x" { ... }` block, not copy-paste.

variable "project_id" {
  description = "The tenant team's project."
  type        = string
}

variable "tenant" {
  description = "Short tenant name, lowercase with dashes, e.g. team-a. Used in resource names."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,14}$", var.tenant))
    error_message = "tenant must be 3-15 chars: lowercase letters, digits, dashes, starting with a letter."
  }
}

variable "bq_location" {
  description = "BigQuery location. Must match the source data: the public thelook_ecommerce dataset is in US."
  type        = string
  default     = "US"
}

variable "labels" {
  type    = map(string)
  default = {}
}
