# SERVICE : Terraform (IaC)
# LAYER   : Governance — the platform's catalog of agents and endpoints
# WHY     : Phase 6a (ADR-014). Agent Registry entries as code: every agent and endpoint the
#           platform vouches for is a reviewed PR, not a click. Lifecycle: PERMANENT (entries
#           are free: no idle cost).

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source = "hashicorp/google"
      # google_agent_registry_service arrived in 7.39.0 (GA provider, June 2026).
      version = ">= 7.39, < 8.0"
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
