# SERVICE : Terraform (IaC)
# LAYER   : Deployment
# WHY     : The ENFORCEABLE half of the data perimeter (network layer). Lifecycle: PERMANENT.
#           The org-level half (VPC Service Controls) lives in terraform/designs/vpc-sc
#           and is not applied — no Organization in this POC (ADR-001, ADR-006).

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
  project = var.team_a_project_id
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
