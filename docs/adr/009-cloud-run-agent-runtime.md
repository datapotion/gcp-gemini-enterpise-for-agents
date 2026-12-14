# ADR-009: Agents on Cloud Run — identity, secrets, egress, delivery

**Status:** Accepted — 2026-12-13 (5a). Runtime comparison completed after 5b/5c.

## Context
The first real agent (`sales-analyst`, team-a) must run with tenant-level isolation, reach models
only through the gateway (ADR-007, ADR-008), and obey the egress lockdown (ADR-006).

## Decision
- **Identity per agent**: `modules/tenant` creates `agt-<agent>` with telemetry, `bigquery.jobUser`
  and `dataViewer` on the team dataset only. No model permissions.
- **Gateway key per agent**: own Apigee app (`<tenant>-<agent>`), key stored by the onboarding script
  as a Secret Manager version; Terraform owns the empty secret and its IAM (key never in state).
  Cloud Run injects it as an environment variable (`--set-secrets`).
- **Network**: Direct VPC egress into team-a's subnet with **`all-traffic`**; a private DNS zone
  `platform.internal` resolves the gateway to its PSC IP.
- **Delivery**: images built by Cloud Build as `sa-cloudbuild-agents` (separate from the Terraform
  identity) into a platform-owned Artifact Registry repo; only team-a's Cloud Run service agent can
  pull. Tags are git commits.
- **Deployment**: `gcloud run deploy` from a script, not Terraform: release cycle of the app, and
  image tags would cause Terraform drift on every release.
- **Who deploys**: the tenant's deploy identity `sa-deploy-team-a`, not the platform pipeline (ADR-010).
- **Access**: `--no-allow-unauthenticated`; callers need `roles/run.invoker`.

## Consequences
- Same code runs on every runtime; only environment variables change.
- Sessions are in memory → single instance. A managed session store is needed for real use.
- Egress mode is a deploy flag, so a wrong deploy silently weakens the perimeter; without an org,
  nothing enforces it (with one: org policy `run.allowedVPCEgress`).
- Every question costs at least two model calls (tool call + answer): request quotas get used fast.

## Alternatives considered
- **One identity per team**: simpler, but one compromised agent exposes everything the team can do.
- **Key in environment variable set directly / baked into the image**: visible in revision config or
  image layers; rotation means redeploying with a new value.
- **Terraform-managed Cloud Run service**: works with `ignore_changes` on the image, but splits the
  release between pipeline and script; kept for later if releases move into CI/CD.
- **Building images on the developer machine**: not allowed here, and unreproducible in general.
