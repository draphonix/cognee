variable "project_id" {
  description = "The GCP project ID"
  type        = string
}

variable "apis_to_enable" {
  description = "List of GCP APIs to enable"
  type        = list(string)
  default = [
    # Compute & Containers
    "container.googleapis.com",
    "compute.googleapis.com",
    # Artifact Registry
    "artifactregistry.googleapis.com",
    # Cloud SQL
    "sqladmin.googleapis.com",
    "servicenetworking.googleapis.com",
    # Security
    "secretmanager.googleapis.com",
    "iamcredentials.googleapis.com",
    # Networking
    "dns.googleapis.com",
    # Monitoring
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "cloudtrace.googleapis.com",
    # CI/CD
    "cloudbuild.googleapis.com",
    "cloudresourcemanager.googleapis.com",
  ]
}
