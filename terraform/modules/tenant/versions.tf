# SERVICE : Terraform module requirements
# LAYER   : Reusable building block
# WHY     : A module declares which providers it needs; the calling stack configures them.

terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
  }
}
