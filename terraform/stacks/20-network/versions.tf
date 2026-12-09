# SERVICE : Terraform (IaC)
# LAYER   : Deployment
# WHY     : Networking for platform + tenants. Lifecycle: PERMANENT (VPCs, subnets,
#           firewalls and peering cost nothing while idle). Cloud NAT, which does
#           cost per hour, is NOT here — it's a per-session stack (terraform/sessions).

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
