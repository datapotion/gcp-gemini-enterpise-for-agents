# SERVICE : Cloud DNS (private zone) + VPC firewall (egress rules)
# LAYER   : Security — data exfiltration controls, network layer
# WHY     : Team A's workloads may talk ONLY to:
#             - Google APIs, through the "restricted" VIP (199.36.153.4/30), which serves
#               only APIs that VPC Service Controls can protect
#             - private 10.x addresses (own subnet, peered platform VPC)
#           Everything else is denied — even if Cloud NAT is switched on.
#
#           What this can NOT do: tell "write to OUR bucket" from "write to an ATTACKER's
#           bucket" — both are storage.googleapis.com on the same IPs. That gap is exactly
#           what VPC Service Controls closes (terraform/designs/vpc-sc).

resource "google_project_service" "dns" {
  service            = "dns.googleapis.com"
  disable_on_destroy = false
}

data "google_compute_network" "team_a" {
  name = "vpc-team-a"
}

# ---- DNS: make *.googleapis.com resolve to the restricted VIP inside vpc-team-a ----
# Two Google API VIPs exist:
#   private.googleapis.com    199.36.153.8/30  -> most Google APIs
#   restricted.googleapis.com 199.36.153.4/30  -> only VPC-SC-supported APIs (the one for perimeters)
resource "google_dns_managed_zone" "googleapis" {
  name        = "googleapis-restricted"
  dns_name    = "googleapis.com."
  description = "Send Google API traffic from vpc-team-a to restricted.googleapis.com"
  visibility  = "private" # only answers queries coming from the listed VPCs

  private_visibility_config {
    networks {
      network_url = data.google_compute_network.team_a.id
    }
  }

  depends_on = [google_project_service.dns]
}

resource "google_dns_record_set" "restricted_a" {
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "restricted.googleapis.com."
  type         = "A"
  ttl          = 300
  rrdatas      = ["199.36.153.4", "199.36.153.5", "199.36.153.6", "199.36.153.7"]
}

resource "google_dns_record_set" "wildcard_cname" {
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "*.googleapis.com."
  type         = "CNAME"
  ttl          = 300
  rrdatas      = ["restricted.googleapis.com."]
}

# ---- Egress firewall: allow-list, then deny everything else ---------------------
# Lower priority NUMBER wins. Allows at 1000, the catch-all deny at 65000.
resource "google_compute_firewall" "allow_egress_restricted_apis" {
  name               = "fw-team-a-egress-allow-restricted-apis"
  network            = data.google_compute_network.team_a.id
  direction          = "EGRESS"
  priority           = 1000
  destination_ranges = ["199.36.153.4/30"]

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }
}

resource "google_compute_firewall" "allow_egress_private" {
  name               = "fw-team-a-egress-allow-private"
  network            = data.google_compute_network.team_a.id
  direction          = "EGRESS"
  priority           = 1000
  destination_ranges = ["10.0.0.0/8"] # own subnet + peered platform VPC

  allow {
    protocol = "all"
  }
}

resource "google_compute_firewall" "deny_egress_all" {
  name               = "fw-team-a-egress-deny-all"
  network            = data.google_compute_network.team_a.id
  direction          = "EGRESS"
  priority           = 65000
  destination_ranges = ["0.0.0.0/0"]

  deny {
    protocol = "all"
  }

  # Log what gets blocked: this is your evidence of attempted exfiltration.
  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}
