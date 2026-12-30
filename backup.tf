# Backup for GKE, opt-in. A cluster you can rebuild from Terraform is
# not the same as workloads you can restore: manifests live in Git, but
# persistent volume data and the exact resource state at 02:00 do not.
# The plan below backs up every namespace on a cron schedule. It is off
# by default because backups cost storage and the secrets decision
# below deserves a deliberate answer, not a default nobody read.
resource "google_project_service" "gke_backup" {
  count = var.enable_cluster_backup ? 1 : 0

  project = var.project_id
  service = "gkebackup.googleapis.com"

  # Turning the plan off must not disable the API out from under other
  # clusters in the project that may be using it.
  disable_on_destroy = false
}

resource "google_gke_backup_backup_plan" "platform" {
  count = var.enable_cluster_backup ? 1 : 0

  name     = "${local.name}-daily"
  cluster  = google_container_cluster.platform.id
  location = var.region
  project  = var.project_id

  backup_schedule {
    cron_schedule = var.backup_cron_schedule
  }

  retention_policy {
    backup_retain_days = var.backup_retain_days
    # Delete lock is the ransomware/accident knob: backups cannot be
    # deleted before this age even by someone with delete permission.
    # It must not exceed the retention period, which the precondition
    # below enforces before the API has to.
    backup_delete_lock_days = var.backup_delete_lock_days
  }

  backup_config {
    all_namespaces      = true
    include_volume_data = var.backup_include_volume_data
    # Secrets are excluded unless explicitly turned on. If secrets come
    # from a secret manager, that system is the source of truth and a
    # restored copy only creates a second, staler one. Turn this on
    # only for clusters where Kubernetes Secrets are the original.
    include_secrets = var.backup_include_secrets
  }

  lifecycle {
    precondition {
      condition     = var.backup_delete_lock_days <= var.backup_retain_days
      error_message = "backup_delete_lock_days must not exceed backup_retain_days: a backup cannot be locked against deletion for longer than it is retained."
    }
  }

  depends_on = [google_project_service.gke_backup]
}
