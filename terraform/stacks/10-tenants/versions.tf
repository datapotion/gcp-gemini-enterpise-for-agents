# SERVICE : Terraform (IaC)
# LAYER   : Deployment
# WHY     : Stack for tenant onboarding + platform-owned data. Lifecycle: PERMANENT.
#           State: gs://<bucket>/stacks/10-tenants (set by the pipeline).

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
