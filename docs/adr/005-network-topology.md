# ADR-005: Per-project VPCs with peering; NAT as a per-session stack

**Status:** Accepted — 2026-12-09

## Context
The reference design for a multi-tenant platform is a **Shared VPC**: the platform owns one VPC in
a host project; tenant projects attach as service projects and use its subnets. Shared VPC requires
an Organization (ADR-001). Some network pieces (Cloud NAT, later GKE) are billed hourly.

## Decision
- One custom-mode VPC per project (`modules/network`), no public IPs, Private Google Access on.
- Non-overlapping IP plan: platform 10.10.0.0/20; team-a 10.20.0.0/20, pods 10.21.0.0/17,
  services 10.22.0.0/20; 10.30.0.0/16 reserved for team-b.
- Platform ↔ team-a VPC peering (non-transitive: tenants can't reach each other via platform).
- Ingress: implied deny, plus allow-internal and IAP-only SSH. Egress: implied allow (tightened in Phase 3).
- **Cloud NAT is a per-session stack** in `terraform/sessions/`, run by a human with
  `scripts/session.sh` and torn down by `scripts/end-of-day.sh`. The pipeline ignores `sessions/`.

## Consequences
- Client-org version: Shared VPC + org policies (`compute.skipDefaultNetworkCreation`,
  `compute.vmExternalIpAccess`, `iam.automaticIamGrantsForDefaultServiceAccounts`).
- The default network must be removed by hand after enabling Compute (no org policy).
- Session stacks bypass PR review. Acceptable for short-lived, low-risk sandbox resources; in a
  client setup they'd run through the pipeline with a scheduled destroy.
