# ADR-004: Per-tenant workload identity, custom roles, dataset-scoped data access

**Status:** Accepted — 2026-12-08

## Context
Multiple teams will run agents on a shared platform. A compromised or buggy agent must not reach
other teams' data, and onboarding a team must be repeatable.

## Decision
- **One service account per tenant workload** (`sa-agent-<tenant>`), created by `modules/tenant`.
- **No service account keys.** Humans test via short-lived impersonation (`serviceAccountTokenCreator`
  on the specific SA, granted temporarily). Workloads use attached identities (Phase 5).
- **Custom role** `agentTelemetryWriter` (logEntries.create, timeSeries.create, traces.patch) instead
  of three broader predefined roles.
- **BigQuery:** `jobUser` on the tenant's own project; `dataViewer` on the tenant's own dataset only.
  No project-level data roles.
- **Pipeline permissions** for new phases are added in bootstrap by a human, not by the pipeline.
- Tenant onboarding = one `module` block in `stacks/10-tenants`.

## Consequences
- Isolation is testable (403s) and repeatable for new tenants.
- `google_*_iam_member` is non-authoritative: manual extra grants are not detected by `plan`.
  Mitigation: audit-log alerts on IAM changes (Phase 8); authoritative bindings where safe.
- In a client org: Google Groups for humans, org policy to disable SA key creation, and possibly
  IAM deny policies to cap what even projectIamAdmin can grant.
