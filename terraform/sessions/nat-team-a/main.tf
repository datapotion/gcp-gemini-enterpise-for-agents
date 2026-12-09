# SERVICE : Cloud Router + Cloud NAT
# LAYER   : Networking (outbound internet for private workloads)
# WHY     : VMs/pods without public IPs can reach Google APIs (Private Google Access)
#           but NOT the internet: no apt-get, no pip install, no calling a non-Google API.
#           Cloud NAT gives them outbound-only internet, through shared NAT IPs.
#
# LIFECYCLE: PER SESSION. A NAT gateway is billed per hour (+ per GB), so it is
# created at the start of a practice session and destroyed at the end:
#   bash scripts/session.sh up   nat-team-a
#   bash scripts/session.sh down nat-team-a     (or scripts/end-of-day.sh)
# Sessions are run by YOU from Cloud Shell, not by the pipeline — see ADR-005.

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
  }

  backend "gcs" {} # prefix sessions/nat-team-a, set by scripts/session.sh
}

variable "team_a_project_id" {
  type = string
}

variable "region" {
  type = string
}

provider "google" {
  project = var.team_a_project_id
  region  = var.region
}

# Read the permanent VPC created by stacks/20-network (not managed here).
data "google_compute_network" "team_a" {
  name = "vpc-team-a"
}

# Cloud NAT is configured ON a Cloud Router (the router itself costs nothing).
resource "google_compute_router" "nat" {
  name    = "rtr-team-a-${var.region}"
  region  = var.region
  network = data.google_compute_network.team_a.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "nat-team-a"
  router                             = google_compute_router.nat.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY" # Google picks the external IPs
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY" # log dropped connections only (cheap, useful)
  }
}
