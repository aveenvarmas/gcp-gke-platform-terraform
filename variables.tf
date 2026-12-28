variable "project_id" {
  description = "GCP project ID that owns every resource. No default on purpose: applying into the wrong project is the one mistake a default makes easy."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a valid GCP project ID: 6-30 characters, lowercase letters, numbers and hyphens, starting with a letter."
  }
}

variable "project_name" {
  description = "Short name used as a prefix for resource names. Lowercase letters, numbers and hyphens only."
  type        = string
  default     = "gke-platform"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,24}$", var.project_name))
    error_message = "project_name must be 3-24 characters: lowercase letters, numbers or hyphens."
  }
}

variable "environment" {
  description = "Environment name, for example dev, staging or prod."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "region" {
  description = "GCP region for the network, router and NAT."
  type        = string
  default     = "us-central1"
}

variable "cluster_location" {
  description = "Location for the cluster: a zone (us-central1-a) for a zonal cluster, or the region itself for a regional control plane. Zonal is cheaper and fine for dev; use the region for anything a team depends on."
  type        = string
  default     = "us-central1-a"
}

variable "release_channel" {
  description = "GKE release channel. REGULAR is the sane default: versions arrive after they have soaked in RAPID, and auto-upgrade keeps the control plane off end-of-life minors."
  type        = string
  default     = "REGULAR"

  validation {
    condition     = contains(["RAPID", "REGULAR", "STABLE"], var.release_channel)
    error_message = "release_channel must be one of: RAPID, REGULAR, STABLE."
  }
}

variable "subnet_cidr" {
  description = "Primary CIDR for node IPs. A /20 gives roughly 4k node addresses, far more than a starting platform needs, without wasting a /16."
  type        = string
  default     = "10.40.0.0/20"

  validation {
    condition     = can(cidrhost(var.subnet_cidr, 0))
    error_message = "subnet_cidr must be a valid CIDR block, for example 10.40.0.0/20."
  }
}

variable "pods_cidr" {
  description = "Secondary CIDR for pod IPs (VPC-native alias IPs). Sized larger than the node range because every node reserves a /24 of pod space by default."
  type        = string
  default     = "10.41.0.0/16"

  validation {
    condition     = can(cidrhost(var.pods_cidr, 0))
    error_message = "pods_cidr must be a valid CIDR block, for example 10.41.0.0/16."
  }
}

variable "services_cidr" {
  description = "Secondary CIDR for Kubernetes Service IPs."
  type        = string
  default     = "10.42.0.0/20"

  validation {
    condition     = can(cidrhost(var.services_cidr, 0))
    error_message = "services_cidr must be a valid CIDR block, for example 10.42.0.0/20."
  }
}

variable "master_ipv4_cidr_block" {
  description = "The /28 range for the private control plane endpoint. Must not overlap the subnet or secondary ranges."
  type        = string
  default     = "172.16.0.0/28"

  validation {
    condition     = can(cidrhost(var.master_ipv4_cidr_block, 0)) && endswith(var.master_ipv4_cidr_block, "/28")
    error_message = "master_ipv4_cidr_block must be a valid /28 CIDR block, for example 172.16.0.0/28."
  }
}

variable "enable_private_endpoint" {
  description = "True removes the public control plane endpoint entirely; kubectl then runs from inside the VPC (VPN, bastion, or a CI runner in the VPC). Nodes are private either way."
  type        = bool
  default     = false
}

variable "master_authorized_networks" {
  description = "CIDRs allowed to reach the public control plane endpoint, as display_name/cidr_block pairs. Empty means no restriction beyond IAM and client certificates, which is only acceptable for a throwaway dev cluster: set this, or enable the private endpoint."
  type = list(object({
    display_name = string
    cidr_block   = string
  }))
  default = []

  validation {
    condition = alltrue([
      for network in var.master_authorized_networks :
      can(cidrhost(network.cidr_block, 0)) && network.cidr_block != "0.0.0.0/0"
    ])
    error_message = "Every master_authorized_networks cidr_block must be a valid CIDR and must not be 0.0.0.0/0; an allow-everything entry is the same as having no list."
  }
}

variable "node_machine_type" {
  description = "Machine type for the default node pool. e2-standard-4 is a reasonable starting point; size from real requests, not habit."
  type        = string
  default     = "e2-standard-4"
}

variable "node_disk_size_gb" {
  description = "Boot disk size per node in GB."
  type        = number
  default     = 50

  validation {
    condition     = var.node_disk_size_gb >= 20 && var.node_disk_size_gb <= 500
    error_message = "node_disk_size_gb must be between 20 and 500."
  }
}

variable "node_min_count" {
  description = "Minimum nodes per zone in the default pool. The autoscaler owns the count between min and max; Terraform sets the bounds."
  type        = number
  default     = 1

  validation {
    condition     = var.node_min_count >= 0
    error_message = "node_min_count must be zero or more."
  }
}

variable "node_max_count" {
  description = "Maximum nodes per zone in the default pool."
  type        = number
  default     = 3

  validation {
    condition     = var.node_max_count >= 1
    error_message = "node_max_count must be at least 1."
  }
}

variable "node_preemptible" {
  description = "Run nodes as Spot VMs. Cheap for batch and dev, wrong for anything that minds disappearing with 30 seconds of notice."
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Block cluster deletion through the API and Terraform until this is set to false and applied. Defaults to true so a stray destroy cannot take the cluster with it; the dev example turns it off."
  type        = bool
  default     = true
}

variable "labels" {
  description = "Extra labels applied to the cluster and node pool, merged over the platform defaults."
  type        = map(string)
  default     = {}
}
