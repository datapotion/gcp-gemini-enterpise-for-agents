# SERVICE : Cloud Storage (GCS)
# LAYER   : Deployment
# WHY     : Terraform "state" is its memory of what it created. On your laptop it
#           can be lost and two people can't share it. In a GCS bucket it is shared
#           (you + Cloud Build), locked during runs, and versioned (undo).

resource "google_storage_bucket" "tf_state" {
  project  = var.platform_project_id
  name     = "${var.platform_project_id}-tfstate" # bucket names are globally unique too
  location = var.region

  # Old versions of the state file are kept = you can roll back a broken state.
  versioning {
    enabled = true
  }

  # Security defaults every platform team should set:
  uniform_bucket_level_access = true       # IAM only, no per-object ACLs
  public_access_prevention    = "enforced" # can never be made public by mistake

  # Protect the state: `terraform destroy` will fail while the bucket has files.
  force_destroy = false

  labels = merge(var.labels, { team = "platform" })
}
