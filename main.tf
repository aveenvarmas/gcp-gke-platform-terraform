locals {
  name = "${var.project_name}-${var.environment}"

  common_labels = merge(
    {
      platform    = var.project_name
      environment = var.environment
      managed-by  = "terraform"
    },
    var.labels,
  )
}
