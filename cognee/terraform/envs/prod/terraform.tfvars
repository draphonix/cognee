# Global
project_id      = "cognee-prod"
region          = "asia-southeast1"
environment     = "prod"
terraform_sa_email = "terraform@cognee-prod.iam.gserviceaccount.com"  # Update with actual

# Network
vpc_cidr              = "10.0.0.0/20"
pods_cidr             = "10.1.0.0/16"
services_cidr         = "10.2.0.0/16"

# GKE
gke_zones                  = ["asia-southeast1-a", "asia-southeast1-b", "asia-southeast1-c"]
gke_authorized_networks    = ["14.162.51.209/32"]  # Your current IP address
deletion_protection        = true

# Cloud SQL
sql_tier                = "db-custom-2-7680"
sql_availability_type   = "ZONAL"  # REGIONAL for HA later
sql_disk_size           = 20
sql_database_name       = "cognee_db"
sql_user_name           = "cognee"
sql_password            = "PLACEHOLDER_UPDATE_FROM_SECRETS"  # Update from Secret Manager

# Load Balancing
ingress_mode            = "l4"  # "l4" or "https"
allowed_source_ips      = ["14.162.51.209/32"]  # Your current IP address

# Application
app_image              = "asia-southeast1-docker.pkg.dev/cognee-prod/cognee/cognee-backend"
replicas               = 1

# Domain (when available, for ingress_mode="https")
app_domain             = ""  # Set when domain available
frontend_domain        = ""  # Set when domain available

# Secrets (references, not values)
secrets_to_create = [
  "cognee-db-password",
  "cognee-default-user-email",
  "cognee-default-user-password",
  "cognee-openai-api-key",
  "cognee-anthropic-api-key"
]

# IAM roles for Cognee API
cognee_api_roles = [
  "roles/secretmanager.secretAccessor",
  "roles/cloudsql.client",
  "roles/monitoring.metricWriter",
]

# APIs to enable
apis_to_enable = [
  "container.googleapis.com",
  "compute.googleapis.com",
  "artifactregistry.googleapis.com",
  "sqladmin.googleapis.com",
  "servicenetworking.googleapis.com",
  "secretmanager.googleapis.com",
  "iamcredentials.googleapis.com",
  "dns.googleapis.com",
  "logging.googleapis.com",
  "monitoring.googleapis.com",
  "cloudtrace.googleapis.com",
  "cloudbuild.googleapis.com",
  "cloudresourcemanager.googleapis.com",
]
