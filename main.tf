locals {
  common_labels = merge(
    {
      environment = var.environment
      managed_by  = "terraform"
      repository  = "terraform-infrastructure"
    },
    var.labels
  )
}

module "app_assets_bucket" {
  source = "./modules/app-bucket"

  project_id        = var.project_id
  bucket_name       = "${var.app_prefix}-${var.environment}-assets"
  location          = "US"
  storage_class     = "STANDARD"
  force_destroy     = var.force_destroy
  retained_versions = var.retained_versions
  labels            = local.common_labels
}

resource "google_cloud_run_v2_job" "default" {
  name                = "my-cloud-run-job"
  location            = "us-central1"
  deletion_protection = false # Set to true in production
  project             = var.project_id

  template {
    template {
      containers {
        image = "us-docker.pkg.dev/cloudrun/container/job:latest"
      }
    }
  }
}
