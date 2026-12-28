# Custom-mode VPC: subnets exist because this file says so, not because
# GCP created one in every region on day one. VPC-native (alias IP)
# addressing means pod IPs are real VPC addresses, so firewall rules,
# flow logs and anything peered to this VPC see pods, not NATed nodes.
resource "google_compute_network" "platform" {
  name                    = local.name
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

resource "google_compute_subnetwork" "nodes" {
  name                     = "${local.name}-nodes"
  region                   = var.region
  network                  = google_compute_network.platform.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }

  # Flow logs at 50% sampling: enough to answer "who talked to whom"
  # during an incident without paying to record every packet.
  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# Private nodes have no external IPs, so egress to the internet (image
# pulls from public registries, package mirrors) goes through Cloud NAT.
# Google APIs are reached privately via private_ip_google_access above
# and never touch the NAT.
resource "google_compute_router" "platform" {
  name    = local.name
  region  = var.region
  network = google_compute_network.platform.id
}

resource "google_compute_router_nat" "platform" {
  name                               = local.name
  router                             = google_compute_router.platform.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.nodes.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# No broad firewall rules here on purpose. GKE creates and manages the
# rules it needs (node-to-node, control plane to kubelet); the implied
# deny-ingress default does the rest. Add narrow, tagged rules for real
# requirements instead of opening ranges "just in case".
