# After the FIRST successful apply:
#   1. cp backend.tf.example backend.tf
#   2. replace the bucket name with `terraform output -raw tf_state_bucket`
#   3. terraform init -migrate-state      (answer "yes")
# Terraform copies its local state file into the bucket. From then on, state
# lives in GCS and the local terraform.tfstate can be deleted.

terraform {
  backend "gcs" {
    bucket = "agentplat-platform-ab838-tfstate"
    prefix = "bootstrap"
  }
}
