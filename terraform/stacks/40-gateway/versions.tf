# SERVICE : Terraform (IaC)
# LAYER   : Deployment
# WHY     : The LLM gateway. Lifecycle: PHASE WINDOW — the Apigee evaluation org is free
#           for ~60 days and takes 30-90 min to provision, so it is created once and kept
#           for Phases 4-6, then removed (ADR-007). The proxy itself is deployed by
#           scripts/apigee-deploy-proxy.sh, not by Terraform.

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

data "google_project" "platform" {
  project_id = var.platform_project_id
}
