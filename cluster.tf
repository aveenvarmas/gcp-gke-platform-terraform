resource "google_container_cluster" "platform" {
  name     = local.name
  location = var.cluster_location

  network    = google_compute_network.platform.id
  subnetwork = google_compute_subnetwork.nodes.id

  # The default node pool cannot be managed the way the pool below is,
  # so it is created with one node and deleted immediately. This is the
  # documented pattern, not a workaround.
  remove_default_node_pool = true
  initial_node_count       = 1

  release_channel {
    channel = var.release_channel
  }

  # VPC-native addressing on the secondary ranges defined in network.tf.
  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  # Private nodes always; the endpoint is a deliberate choice. A public
  # endpoint with no authorized networks is reachable from anywhere and
  # relies on IAM alone, so the precondition below refuses that
  # combination outside dev.
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = var.enable_private_endpoint
    master_ipv4_cidr_block  = var.master_ipv4_cidr_block
  }

  dynamic "master_authorized_networks_config" {
    for_each = length(var.master_authorized_networks) > 0 ? [1] : []
    content {
      dynamic "cidr_blocks" {
        for_each = var.master_authorized_networks
        content {
          display_name = cidr_blocks.value.display_name
          cidr_block   = cidr_blocks.value.cidr_block
        }
      }
    }
  }

  # Workload Identity: pods authenticate as their own GCP service
  # accounts. Combined with GKE_METADATA on the node pool, the node
  # credentials are not reachable from a pod at all.
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Dataplane V2 (eBPF) instead of kube-proxy and the Calico network
  # policy addon: NetworkPolicy is enforced natively and policy
  # decisions are visible in flow logs.
  datapath_provider = "ADVANCED_DATAPATH"

  addons_config {
    http_load_balancing {
      disabled = false
    }
    horizontal_pod_autoscaling {
      disabled = false
    }
    gce_persistent_disk_csi_driver_config {
      enabled = true
    }
    # The backup agent only runs when a backup plan is actually
    # wanted; see backup.tf.
    gke_backup_agent_config {
      enabled = var.enable_cluster_backup
    }
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
    managed_prometheus {
      enabled = true
    }
  }

  # Upgrades happen in a window someone chose, not whenever the release
  # channel feels like it. Daily 03:00-07:00 UTC; move it to your
  # quietest hours.
  maintenance_policy {
    daily_maintenance_window {
      start_time = "03:00"
    }
  }

  resource_labels     = local.common_labels
  deletion_protection = var.deletion_protection

  lifecycle {
    precondition {
      condition     = var.environment == "dev" || var.enable_private_endpoint || length(var.master_authorized_networks) > 0
      error_message = "Outside dev, either enable the private endpoint or set master_authorized_networks. A public endpoint open to the world is not a staging/prod configuration."
    }
  }
}

resource "google_container_node_pool" "default" {
  name     = "${local.name}-default"
  location = var.cluster_location
  cluster  = google_container_cluster.platform.name

  autoscaling {
    min_node_count = var.node_min_count
    max_node_count = var.node_max_count
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type = var.node_machine_type
    disk_size_gb = var.node_disk_size_gb
    disk_type    = "pd-balanced"
    image_type   = "COS_CONTAINERD"
    spot         = var.node_preemptible

    service_account = google_service_account.nodes.email
    # cloud-platform scope looks broad, but with a dedicated service
    # account the IAM roles in iam.tf are the real boundary; narrower
    # legacy scopes only get in the way of that model.
    oauth_scopes = ["https://www.googleapis.com/auth/cloud-platform"]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    labels = local.common_labels

    metadata = {
      disable-legacy-endpoints = "true"
    }
  }

  lifecycle {
    precondition {
      condition     = var.node_max_count >= var.node_min_count
      error_message = "node_max_count must be greater than or equal to node_min_count."
    }
  }
}
