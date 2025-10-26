variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "k8s_namespace" {
  description = "Kubernetes namespace"
  type        = string
  default     = "cognee"
}

variable "k8s_service_account" {
  description = "Kubernetes service account name"
  type        = string
  default     = "cognee-api"
}

variable "cognee_api_roles" {
  description = "IAM roles for Cognee API service account"
  type        = list(string)
  default = [
    "roles/secretmanager.secretAccessor",
    "roles/cloudsql.client",
    "roles/monitoring.metricWriter",
  ]
}

variable "create_terraform_sa" {
  description = "Whether to create Terraform service account"
  type        = bool
  default     = false
}

variable "terraform_roles" {
  description = "IAM roles for Terraform service account"
  type        = list(string)
  default = [
    "roles/editor",
    "roles/storage.admin",
    "roles/iam.serviceAccountUser",
  ]
}
