output "environment" {
  description = "Active deployment environment"
  value       = var.environment
}

output "assets_bucket_name" {
  description = "Name of the provisioned application assets GCS bucket"
  value       = module.app_assets_bucket.bucket_name
}

output "assets_bucket_url" {
  description = "GCS URI of the provisioned application assets bucket"
  value       = module.app_assets_bucket.bucket_url
}
