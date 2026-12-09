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

output "team_a_subnet" {
  value = module.vpc_team_a.subnet_name
}
