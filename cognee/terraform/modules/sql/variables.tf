variable "environment" {
  description = "Environment name"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
}

variable "vpc_id" {
  description = "VPC network ID"
  type        = string
}

variable "tier" {
  description = "Cloud SQL machine type"
  type        = string
}

variable "availability_type" {
  description = "Availability type: ZONAL or REGIONAL"
  type        = string
}

variable "disk_size" {
  description = "Disk size in GB"
  type        = number
}

variable "database_name" {
  description = "Database name"
  type        = string
}

variable "username" {
  description = "Database username"
  type        = string
}

variable "password" {
  description = "Database password"
  type        = string
  sensitive   = true
}

variable "deletion_protection" {
  description = "Enable deletion protection"
  type        = bool
  default     = true
}

variable "sql_peering_ready" {
  description = "Dependency to ensure SQL peering is ready"
  type        = any
}

variable "terraform_sa_email" {
  description = "Terraform service account email"
  type        = string
}
