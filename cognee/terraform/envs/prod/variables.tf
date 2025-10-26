# Global
variable "project_id" {
  description = "The GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "terraform_sa_email" {
  description = "Terraform service account email"
  type        = string
}

# Network
variable "vpc_cidr" {
  description = "CIDR for VPC primary subnet"
  type        = string
}

variable "pods_cidr" {
  description = "CIDR for GKE pods"
  type        = string
}

variable "services_cidr" {
  description = "CIDR for GKE services"
  type        = string
}

# GKE
variable "gke_zones" {
  description = "List of zones for GKE cluster"
  type        = list(string)
}

variable "gke_authorized_networks" {
  description = "Authorized networks for GKE control plane"
  type        = list(string)
}

variable "deletion_protection" {
  description = "Enable deletion protection"
  type        = bool
}

# Cloud SQL
variable "sql_tier" {
  description = "Cloud SQL machine tier"
  type        = string
}

variable "sql_availability_type" {
  description = "Cloud SQL availability type"
  type        = string
}

variable "sql_disk_size" {
  description = "Cloud SQL disk size in GB"
  type        = number
}

variable "sql_database_name" {
  description = "Cloud SQL database name"
  type        = string
}

variable "sql_user_name" {
  description = "Cloud SQL username"
  type        = string
}

variable "sql_password" {
  description = "Cloud SQL password"
  type        = string
  sensitive   = true
}

# Load Balancing
variable "ingress_mode" {
  description = "Ingress mode: l4 or https"
  type        = string
}

variable "allowed_source_ips" {
  description = "Allowed source IP ranges"
  type        = list(string)
}

# Application
variable "app_image" {
  description = "Docker image for the application"
  type        = string
}

variable "replicas" {
  description = "Number of application replicas"
  type        = number
}

# Domain
variable "app_domain" {
  description = "Application domain (for HTTPS)"
  type        = string
}

variable "frontend_domain" {
  description = "Frontend domain (for HTTPS)"
  type        = string
}

# Secrets
variable "secrets_to_create" {
  description = "List of secrets to create"
  type        = list(string)
}

# IAM
variable "cognee_api_roles" {
  description = "IAM roles for Cognee API service account"
  type        = list(string)
}

# APIs
variable "apis_to_enable" {
  description = "GCP APIs to enable"
  type        = list(string)
}
