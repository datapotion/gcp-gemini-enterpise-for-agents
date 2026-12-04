# ADR-002: Terraform state in GCS; Cloud Build runs Terraform as a dedicated service account

**Status:** Accepted — 2026-12-04

## Context
State on one person's machine is lost easily and can't be shared with a pipeline.
People running `terraform apply` from their own logins means no review trail.

## Decision
- State in a GCS bucket: versioned, uniform bucket-level access, public access prevention enforced.
- Cloud Build (not GitHub Actions — already in GCP, no external identity to federate) runs
  Terraform as `sa-cloudbuild-terraform`.
- The CI service account gets roles **per phase**, added in code. No `roles/owner`, no `roles/editor`.
- Bootstrap (this folder) is the one exception: applied by a human once, because the pipeline
  can't create itself.

## Consequences
- Every infrastructure change after bootstrap goes through git → review → pipeline.
- `roles/resourcemanager.projectIamAdmin` on the CI SA is a privilege-escalation path; mitigated
  by restricting who can run builds as this SA (`iam.serviceAccountUser`) — Phase 0b.
