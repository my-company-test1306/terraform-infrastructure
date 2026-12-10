variable "project_id" {
  description = "Target GCP project ID for this environment"
  type        = string
}

variable "region" {
  description = "Default GCP region for regional resources"
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Deployment environment name (dev, stg, prod)"
  type        = string

  validation {
    condition     = contains(["dev", "stg", "prod"], var.environment)
    error_message = "Environment must be one of: dev, stg, prod."
  }
}

variable "app_prefix" {
  description = "Unique prefix used when naming GCP resources"
  type        = string
  default     = "app-1306"
}

variable "force_destroy" {
  description = "Allow deleting non-empty buckets during teardown"
  type        = bool
  default     = false
}

variable "retained_versions" {
  description = "Number of archived object versions to keep before deletion"
  type        = number
  default     = 3
}

variable "labels" {
  description = "Common labels applied to all provisioned resources"
  type        = map(string)
  default     = {}
}
