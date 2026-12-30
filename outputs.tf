output "cluster_name" {
  description = "Name of the GKE cluster."
  value       = google_container_cluster.platform.name
}

output "cluster_location" {
  description = "Location (zone or region) of the GKE cluster."
  value       = google_container_cluster.platform.location
}

output "cluster_endpoint" {
  description = "Control plane endpoint. Private when enable_private_endpoint is true."
  value       = google_container_cluster.platform.endpoint
  sensitive   = true
}

output "cluster_ca_certificate" {
  description = "Base64-encoded cluster CA certificate, for building a kubeconfig outside gcloud."
  value       = google_container_cluster.platform.master_auth[0].cluster_ca_certificate
  sensitive   = true
}

output "get_credentials_command" {
  description = "Command that writes a kubeconfig entry for this cluster."
  value       = "gcloud container clusters get-credentials ${google_container_cluster.platform.name} --location ${google_container_cluster.platform.location} --project ${var.project_id}"
}

output "workload_identity_pool" {
  description = "Workload Identity pool. Bind a Kubernetes service account to a GCP service account against this pool; see README.md."
  value       = "${var.project_id}.svc.id.goog"
}

output "node_service_account_email" {
  description = "Email of the least-privilege node service account."
  value       = google_service_account.nodes.email
}

output "network_name" {
  description = "Name of the platform VPC."
  value       = google_compute_network.platform.name
}

output "subnet_name" {
  description = "Name of the node subnet, with pods/services secondary ranges."
  value       = google_compute_subnetwork.nodes.name
}

output "backup_plan_name" {
  description = "Name of the Backup for GKE plan, or null when enable_cluster_backup is false."
  value       = try(google_gke_backup_backup_plan.platform[0].name, null)
}
