# SERVICE : Terraform (IaC)
# LAYER   : Deployment
# WHY     : First stack applied by Cloud Build, not by you. Lifecycle: PERMANENT.
#
# backend "gcs" {} is left EMPTY on purpose ("partial configuration"): the
# pipeline passes bucket + prefix at `terraform init` time, so every stack uses
# the same code pattern and gets its own state path: stacks/<folder-name>.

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
