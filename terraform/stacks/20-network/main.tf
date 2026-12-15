# SERVICE : VPC networks + VPC Network Peering (+ Compute / IAP APIs)
# LAYER   : Networking
# WHY     : One VPC per project, connected by peering.
#           In a client org this would be ONE Shared VPC owned by the platform
#           (host project) with tenant projects attached — but Shared VPC needs an
#           Organization, which this POC doesn't have. See docs/adr/005.
#
# IP PLAN (non-overlapping, so networks can be connected later):
#   platform  primary   10.10.0.0/20
#   team-a    primary   10.20.0.0/20   (VMs, GKE nodes)
#             pods      10.21.0.0/17   (GKE pod IPs, Phase 5)
#             services  10.22.0.0/20   (GKE service IPs, Phase 5)
#             agent-rt  10.20.16.0/28  (Agent Runtime PSC interfaces, Phase 5b)
#   reserved for team-b 10.30.0.0/16 ...

locals {
  projects = {
    platform = var.platform_project_id
    team_a   = var.team_a_project_id
  }
  network_apis = ["compute.googleapis.com", "iap.googleapis.com"]
}

resource "google_project_service" "network" {
  for_each = {
    for pair in setproduct(keys(local.projects), local.network_apis) :
    "${pair[0]}|${pair[1]}" => { project = local.projects[pair[0]], service = pair[1] }
  }

  project            = each.value.project
  service            = each.value.service
  disable_on_destroy = false
}

module "vpc_platform" {
  source = "../../modules/network"

  project_id  = var.platform_project_id
  name        = "platform"
  region      = var.region
  subnet_cidr = "10.10.0.0/20"

  depends_on = [google_project_service.network]
}

module "vpc_team_a" {
  source = "../../modules/network"

  project_id  = var.team_a_project_id
  name        = "team-a"
  region      = var.region
  subnet_cidr = "10.20.0.0/20"
  secondary_ranges = {
    pods     = "10.21.0.0/17"
    services = "10.22.0.0/20"
  }
  allow_iap_ssh = true

  depends_on = [google_project_service.network]
}

# Peering needs BOTH sides. It is NOT transitive: if team-b also peers with
# platform, team-a still can't reach team-b. That's a feature (isolation).
resource "google_compute_network_peering" "platform_to_team_a" {
  name         = "peer-platform-to-team-a"
  network      = module.vpc_platform.network_self_link
  peer_network = module.vpc_team_a.network_self_link
}

resource "google_compute_network_peering" "team_a_to_platform" {
  name         = "peer-team-a-to-platform"
  network      = module.vpc_team_a.network_self_link
  peer_network = module.vpc_platform.network_self_link

  # Two peering operations at once on the same networks can conflict.
  depends_on = [google_compute_network_peering.platform_to_team_a]
}

# ---- Phase 5b: a door for Agent Runtime into team-a's VPC (PSC interface, ADR-011) --------------
# Agent Runtime runs agents in a GOOGLE-owned project. To reach our private gateway it needs a
# network interface inside our VPC: a Private Service Connect INTERFACE (PSC-I). We offer it a
# NETWORK ATTACHMENT, which says "producers may plug an interface into THIS subnet".
#   PSC endpoint  (Phase 4): WE reach INTO a Google-managed service (Apigee)    consumer → producer
#   PSC interface (Phase 5b): a Google-managed service reaches INTO our VPC     producer → consumer
# Its own small subnet (min /28), so firewall rules and logs can tell Agent Runtime traffic apart.
# Inside 10.0.0.0/8, so Phase 3's egress rules already allow it to reach the gateway (10.20.0.100).
resource "google_compute_subnetwork" "team_a_agent_runtime" {
  project                  = var.team_a_project_id
  name                     = "snet-team-a-agent-runtime"
  region                   = var.region
  network                  = module.vpc_team_a.network_self_link
  ip_cidr_range            = "10.20.16.0/28"
  private_ip_google_access = true
}

resource "google_compute_network_attachment" "team_a_agents" {
  project     = var.team_a_project_id
  name        = "na-team-a-agents"
  region      = var.region
  description = "Agent Runtime agents of team-a plug in here (PSC interface)"
  subnetworks = [google_compute_subnetwork.team_a_agent_runtime.self_link]

  # MANUAL, not the docs' AUTOMATIC: no producer is accepted unless allowed. Agent Platform's
  # service agent updates the accept list itself when an agent is deployed (it gets the rights for
  # that in 50-agent-delivery), so the platform keeps control over who may update it.
  connection_preference = "ACCEPT_MANUAL"

  # The service agent edits the accept lists: don't let the next apply undo its changes.
  lifecycle {
    ignore_changes = [producer_accept_lists, producer_reject_lists]
  }
}

output "team_a_network_attachment" {
  value = google_compute_network_attachment.team_a_agents.id
}

output "team_a_subnet" {
  value = module.vpc_team_a.subnet_name
}
