# SERVICE : Private Service Connect (consumer endpoint) in team-a's VPC
# LAYER   : Networking — tenant → gateway
# WHY     : Team A reaches the gateway at a PRIVATE address in its own subnet, 10.20.0.100.
#           Traffic never crosses the internet, and Phase 3's egress lockdown already
#           allows 10.0.0.0/8 — so no firewall change is needed.
#           PSC vs peering: PSC exposes ONE service at ONE IP; peering joins whole networks.

resource "google_compute_address" "apigee_psc" {
  project      = var.team_a_project_id
  name         = "ip-apigee-psc"
  region       = var.region
  subnetwork   = "projects/${var.team_a_project_id}/regions/${var.region}/subnetworks/snet-team-a-${var.region}"
  address_type = "INTERNAL"
  address      = "10.20.0.100"
}

resource "google_compute_forwarding_rule" "apigee_psc" {
  project               = var.team_a_project_id
  name                  = "psc-apigee"
  region                = var.region
  network               = "projects/${var.team_a_project_id}/global/networks/vpc-team-a"
  ip_address            = google_compute_address.apigee_psc.id
  target                = google_apigee_instance.main.service_attachment
  load_balancing_scheme = "" # empty = PSC endpoint, not a load balancer
}

output "team_a_gateway_ip" {
  value = google_compute_address.apigee_psc.address
}
