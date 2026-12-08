# ADR-003: PR → plan, merge → approved apply, one state per stack

**Status:** Accepted — 2026-12-07

## Context
After bootstrap, infrastructure must change only through reviewed code, run by a non-human
identity. The project also needs stacks with different lifecycles (permanent vs per-session),
which must not share state.

## Decision
- Cloud Build 2nd-gen GitHub connection (created once in the console/gcloud — needs browser OAuth).
- Trigger `terraform-plan-on-pr`: PRs to master run init/validate/plan for every `terraform/stacks/*`.
  External contributors' PRs need an owner's `/gcbrun` comment.
- Trigger `terraform-apply-on-merge`: pushes to master run plan → apply of the saved plan,
  **after manual approval** in Cloud Build.
- Both run as `sa-cloudbuild-terraform`; both ignore changes outside `terraform/stacks/**` and `cloudbuild/**`.
- Each stack uses `backend "gcs" {}` (partial config); the pipeline sets `prefix=stacks/<folder>`.

## Consequences
- Stacks run in folder-name order (`05-…`, `10-…`) — the number prefix is the dependency order.
- Every apply runs every stack; fine at POC scale. At enterprise scale: per-stack triggers or
  only changed stacks.
- Manual pieces outside Terraform: the GitHub connection and the Secret Manager role for the
  Cloud Build service agent (documented in the Phase 0b runbook).
- Provider lock files for stacks are generated in CI each run (not committed) — acceptable for a
  POC; production would commit them.
