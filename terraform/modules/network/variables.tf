# SERVICE : Terraform module inputs
# LAYER   : Networking (reusable)

variable "project_id" {
  type = string
}

variable "name" {
  description = "Short name; the VPC becomes vpc-<name>, the subnet snet-<name>-<region>."
  type        = string
}

variable "region" {
  type = string
}

variable "subnet_cidr" {
  description = "Primary range of the subnet (VM / node IPs). Must not overlap any network you will ever connect to."
  type        = string
}

variable "secondary_ranges" {
  description = "Extra ranges on the subnet, e.g. { pods = \"10.21.0.0/17\", services = \"10.22.0.0/20\" } for GKE."
  type        = map(string)
  default     = {}
}

variable "allow_iap_ssh" {
  description = "Allow SSH only from Google's IAP range to VMs tagged iap-ssh (no public IPs needed)."
  type        = bool
  default     = false
}
