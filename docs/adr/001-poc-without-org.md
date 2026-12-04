# ADR-001: POC runs in a personal GCP account with no organization

**Status:** Accepted — 2026-12-04

## Context
A real enterprise landing zone is: Organization → Folders (platform, team-a, …) →
Projects, with Org Policies (allowed regions, no public IPs, no SA keys) and
VPC Service Controls perimeters. All of these hang off the Organization resource.
A personal Gmail account has no Organization.

## Decision
- Use **projects** as the tenancy boundary: `platform` (shared services) and `team-a` (tenant).
- **Build for real**: projects, IAM, networking, Apigee, runtimes, monitoring, CI/CD.
- **Write but do not enforce**: VPC-SC perimeter and org policies — Terraform modules are
  written and reviewed, applied only if an org becomes available (domain + Cloud Identity Free).

## Consequences
- Cannot demonstrate a live VPC-SC violation; can explain the design and dry-run approach.
- Interview framing: state the gap openly and explain how it is closed in a client org.
