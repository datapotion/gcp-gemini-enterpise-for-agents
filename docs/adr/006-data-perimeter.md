# ADR-006: Data perimeter — enforce the network layer now, design VPC-SC for the org

**Status:** Accepted — 2026-12-09

## Context
Agents read sensitive tenant data and can call Google APIs. IAM alone can't stop an authorised
identity copying data to a resource in another project. VPC Service Controls solves this but needs
an Organization (ADR-001).

## Decision
- **Enforced now** (`stacks/30-data-perimeter`, team-a VPC):
  private DNS zone `googleapis.com` → `restricted.googleapis.com` (199.36.153.4/30);
  egress allow 443 to the restricted VIP, allow 10.0.0.0/8, deny-all-egress (logged) at priority 65000.
- **Designed** (`designs/vpc-sc`, validated + planned, not applied): one perimeter per tenant,
  restricted services {BigQuery, Storage, Agent Platform (aiplatform), Secret Manager},
  VPC-accessible services = restricted only, ingress for the CI identity (BigQuery),
  egress for the agent to `bigquery-public-data` (BigQuery). Dry-run (`spec` only) first.
- Platform project gets no egress lockdown yet: Apigee (Phase 4) needs outbound access.

## Consequences
- Proven gap: the network layer cannot distinguish same-API destinations in different projects.
- Tenant workloads can no longer reach the public internet even with NAT. Phase 5 must use
  Artifact Registry and add `pkg.dev` to the restricted DNS setup.
- Enforcing VPC-SC in a client org: dry run ≥ 1–2 weeks, review violation logs
  (`vpcServiceControlsUniqueIdentifier`), add rules, then move `spec` → `status`.
