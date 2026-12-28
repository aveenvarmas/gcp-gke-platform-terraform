# Nodes run as their own least-privilege service account, never the
# default Compute Engine service account, which historically carries
# Editor on the project. Workloads get their own identities through
# Workload Identity (enabled on the cluster), so this account only needs
# what the node itself does: write logs and metrics, and pull images.
resource "google_service_account" "nodes" {
  account_id   = "${local.name}-nodes"
  display_name = "GKE nodes for ${local.name}"
  description  = "Node identity for ${local.name}. Workloads use Workload Identity, not this account."
}

resource "google_project_iam_member" "nodes_logging" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_project_iam_member" "nodes_monitoring_writer" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_project_iam_member" "nodes_monitoring_viewer" {
  project = var.project_id
  role    = "roles/monitoring.viewer"
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

# Lets nodes pull from Artifact Registry in this project. Scope this
# down to specific repositories (google_artifact_registry_repository_iam_member)
# once there are repositories worth scoping to.
resource "google_project_iam_member" "nodes_artifact_registry" {
  project = var.project_id
  role    = "roles/artifactregistry.reader"
  member  = "serviceAccount:${google_service_account.nodes.email}"
}
