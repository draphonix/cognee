variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
}

variable "terraform_sa_email" {
  description = "Terraform service account email"
  type        = string
}

variable "cognee_api_sa_email" {
  description = "Cognee API service account email"
  type        = string
}
