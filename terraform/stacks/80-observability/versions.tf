# SERVICE : Terraform (IaC)
# LAYER   : Operations — observability and cost (Phase 8, ADR-015)
# WHY     : Everything that turns gateway and agent telemetry into answers: the token log in
#           BigQuery, metrics, one dashboard, alerts, and the dataset the billing export fills.
#           Lifecycle: PERMANENT. Idle cost: none (logs, metrics and BigQuery bill by volume).

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
  }

  backend "gcs" {}
}

provider "google" {
  project = var.platform_project_id
  region  = var.region
}

variable "platform_project_id" {
  type = string
}

variable "team_a_project_id" {
  type = string
}

variable "region" {
  type = string
}

locals {
  # The gateway's MessageLogging policy (ML-UsageLog) writes here: one JSON line per request.
  usage_log_name = "projects/${var.platform_project_id}/logs/llm-gateway-usage"
  labels         = { env = "poc", managed-by = "terraform", team = "platform" }
}
