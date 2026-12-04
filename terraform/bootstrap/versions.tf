# SERVICE : Terraform (IaC) — no GCP service here
# LAYER   : Deployment
# WHY     : Pins Terraform and provider versions so every run (yours in Cloud Shell,
#           later Cloud Build's) behaves the same.

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
  }

  # STATE: starts LOCAL on the first run (the bucket doesn't exist yet).
  # After the first apply, copy backend.tf.example -> backend.tf and run
  #   terraform init -migrate-state
  # See docs/phases/phase-0-bootstrap.md step 5.
}
