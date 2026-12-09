# SERVICE : VPC Service Controls (Access Context Manager: access policy + service perimeter)
# LAYER   : Security — data exfiltration controls, API layer
# STATUS  : DESIGN ONLY. Needs an Organization, which this POC doesn't have (ADR-001).
#           Not under terraform/stacks/, so the pipeline never runs it.
#           You CAN run `init -backend=false`, `validate` and `plan` (plan only describes);
#           `apply` would fail: the access policy must belong to a real organization.
#
# WHAT A PERIMETER DOES
#   A fence around PROJECTS (not networks). For the listed Google APIs, calls are allowed only
#   if BOTH caller and resource are inside the fence — or an ingress/egress rule allows it.
#   So a stolen token used from home can't read team-a's BigQuery, and team-a's agent can't
#   copy data to a bucket in a project outside the fence — even with valid IAM permissions.
#   IAM answers "WHO may access?"; VPC-SC answers "from WHERE / to WHERE may data move?".

terraform {
  required_version = ">= 1.5"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
  }
}

provider "google" {}

variable "org_id" {
  description = "Numeric organization ID. Placeholder in this POC."
  type        = string
}

variable "team_a_project_number" {
  type = string
}

variable "ci_service_account" {
  description = "Terraform CI identity (runs OUTSIDE the perimeter, in the platform project)."
  type        = string
}

variable "team_a_agent_service_account" {
  type = string
}

locals {
  # APIs the fence protects. Only services that support VPC-SC can be listed.
  restricted_services = [
    "bigquery.googleapis.com",
    "storage.googleapis.com",
    "aiplatform.googleapis.com", # Gemini Enterprise Agent Platform (ex-Vertex AI) — models, Agent Runtime
    "secretmanager.googleapis.com",
  ]
}

# One access policy per organization: the container for perimeters and access levels.
resource "google_access_context_manager_access_policy" "org" {
  parent = "organizations/${var.org_id}"
  title  = "agent-platform-policy"
}

resource "google_access_context_manager_service_perimeter" "tenant_team_a" {
  parent         = "accessPolicies/${google_access_context_manager_access_policy.org.name}"
  name           = "accessPolicies/${google_access_context_manager_access_policy.org.name}/servicePerimeters/tenant_team_a"
  title          = "tenant_team_a"
  perimeter_type = "PERIMETER_TYPE_REGULAR"

  # DRY RUN: only `spec` is set, no `status`. Violations are LOGGED, nothing is blocked.
  # Run like this for 1-2 weeks, fix legitimate flows with rules, THEN move spec -> status.
  # Enforcing on day one is how platform teams break production.
  use_explicit_dry_run_spec = true

  spec {
    resources           = ["projects/${var.team_a_project_number}"]
    restricted_services = local.restricted_services

    # Inside vpc-team-a, only the restricted services are callable at all
    # (pairs with the restricted.googleapis.com DNS in stacks/30-data-perimeter).
    vpc_accessible_services {
      enable_restriction = true
      allowed_services   = ["RESTRICTED-SERVICES"]
    }

    # INGRESS: Cloud Build runs OUTSIDE the fence but must manage team-a's datasets.
    ingress_policies {
      ingress_from {
        identities = ["serviceAccount:${var.ci_service_account}"]
        sources {
          access_level = "*" # from any network; identity is what's trusted here
        }
      }
      ingress_to {
        resources = ["projects/${var.team_a_project_number}"]
        operations {
          service_name = "bigquery.googleapis.com"
          method_selectors {
            method = "*"
          }
        }
      }
    }

    # EGRESS: the team-a view reads bigquery-public-data, which is OUTSIDE the fence.
    # Without this rule the agent's query fails once enforced — the dry run would show it.
    egress_policies {
      egress_from {
        identities = ["serviceAccount:${var.team_a_agent_service_account}"]
      }
      egress_to {
        resources = ["*"] # tighten to projects/<bigquery-public-data number> in a real rollout
        operations {
          service_name = "bigquery.googleapis.com"
          method_selectors {
            method = "*"
          }
        }
      }
    }
  }
}
