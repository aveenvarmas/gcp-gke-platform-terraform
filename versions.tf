terraform {
  required_version = ">= 1.6.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }

  # Configure a remote backend before using this for anything shared.
  # Kept commented out so `terraform init -backend=false` and validation
  # work out of the box in CI. See README.md for the GCS backend example.
  # backend "gcs" {}
}

provider "google" {
  project = var.project_id
  region  = var.region
}
