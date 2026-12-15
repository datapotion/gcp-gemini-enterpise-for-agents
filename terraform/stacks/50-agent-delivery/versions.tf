# SERVICE : Terraform (IaC)
# LAYER   : Deployment
# WHY     : How agents get delivered: the shared image registry and the permissions to push to
#           it and pull from it. Lifecycle: PERMANENT. The agents' runtime services themselves
#           (Cloud Run, later Agent Runtime / GKE) are deployed by scripts: they change with every
#           release, and their image tag would fight with Terraform (drift on every deploy).

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = ">= 6.0, < 8.0"
    }
  }

  backend "gcs" {}
}

provider "google" {
  project = var.platform_project_id
  region  = var.region
}

# Only for google_project_service_identity (forces a service agent to exist), which is beta-only.
provider "google-beta" {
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

data "google_project" "team_a" {
  project_id = var.team_a_project_id
}
