# SERVICE : VPC network (Compute Engine networking): VPC, subnet, firewall rules
# LAYER   : Networking
# WHY     : A deliberate private network instead of the "default" one:
#             - custom subnets only, with an IP plan (no auto-created subnets in every region)
#             - Private Google Access: VMs/pods WITHOUT public IPs can still call Google APIs
#             - ingress closed by default; only internal traffic + SSH via IAP
#           GCP firewalls have two IMPLIED rules you never see: deny all ingress,
#           allow all egress. We only add the ingress we want.

resource "google_compute_network" "this" {
  project                 = var.project_id
  name                    = "vpc-${var.name}"
  auto_create_subnetworks = false      # custom mode: we choose every range
  routing_mode            = "REGIONAL" # routes learned by Cloud Routers stay in their region
}

resource "google_compute_subnetwork" "this" {
  project       = var.project_id
  name          = "snet-${var.name}-${var.region}"
  region        = var.region
  network       = google_compute_network.this.id
  ip_cidr_range = var.subnet_cidr

  # Workloads without public IPs can reach *.googleapis.com (BigQuery, Gemini...)
  # over Google's network. It does NOT give general internet access (that's NAT).
  private_ip_google_access = true

  # Extra ranges inside the same subnet, used by GKE for pod and service IPs.
  dynamic "secondary_ip_range" {
    for_each = var.secondary_ranges
    content {
      range_name    = secondary_ip_range.key
      ip_cidr_range = secondary_ip_range.value
    }
  }

  # VPC flow logs are off: useful for forensics, but they cost money (log volume).
}

# Anything inside this subnet (incl. GKE pod/service ranges) may talk to anything else inside it.
resource "google_compute_firewall" "allow_internal" {
  project       = var.project_id
  name          = "fw-${var.name}-allow-internal"
  network       = google_compute_network.this.id
  direction     = "INGRESS"
  priority      = 1000
  source_ranges = concat([var.subnet_cidr], values(var.secondary_ranges))

  allow {
    protocol = "all"
  }
}

# SSH only from Identity-Aware Proxy's range, only to VMs tagged "iap-ssh".
# IAP checks the caller's IAM identity first, so no VM needs a public IP or open port 22.
resource "google_compute_firewall" "allow_iap_ssh" {
  count = var.allow_iap_ssh ? 1 : 0

  project       = var.project_id
  name          = "fw-${var.name}-allow-iap-ssh"
  network       = google_compute_network.this.id
  direction     = "INGRESS"
  priority      = 1000
  source_ranges = ["35.235.240.0/20"] # Google's published IAP TCP-forwarding range
  target_tags   = ["iap-ssh"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}
