terraform {
  required_version = ">= 1.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }

  backend "gcs" {
    bucket = "cognee-terraform-state"
    prefix = "envs/prod"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# Enable GCP APIs
module "project_services" {
  source = "../../modules/project_services"

  project_id     = var.project_id
  apis_to_enable = var.apis_to_enable
}

# Network infrastructure (depends on APIs being fully enabled)
module "network" {
  source = "../../modules/network"
  depends_on = [module.project_services]

  environment       = var.environment
  region            = var.region
  vpc_cidr          = var.vpc_cidr
  pods_cidr         = var.pods_cidr
  services_cidr     = var.services_cidr
  ingress_mode      = var.ingress_mode
  allowed_source_ips = var.allowed_source_ips
}

# GKE Autopilot cluster (implicitly depends on network through resource references)
module "gke_autopilot" {
  source = "../../modules/gke_autopilot"

  environment         = var.environment
  project_id          = var.project_id
  region              = var.region
  zones               = var.gke_zones
  vpc_id              = module.network.vpc_id
  subnet_id           = module.network.subnet_id
  pods_range_name     = module.network.pods_range_name
  services_range_name = module.network.services_range_name
  authorized_networks = var.gke_authorized_networks
  deletion_protection = var.deletion_protection
}

# IAM and service accounts (depends on APIs and GKE cluster for Workload Identity)
module "iam" {
  source = "../../modules/iam"
  depends_on = [module.project_services, module.gke_autopilot]

  project_id          = var.project_id
  environment         = var.environment
  k8s_namespace       = "cognee"
  k8s_service_account = "cognee-api"
  cognee_api_roles    = var.cognee_api_roles
  create_terraform_sa = false  # Assume already created
  terraform_roles     = []
}

# Cloud SQL PostgreSQL (depends on network and APIs)
module "sql" {
  source = "../../modules/sql"
  depends_on = [module.network, module.project_services]

  environment        = var.environment
  project_id         = var.project_id
  region             = var.region
  vpc_id             = module.network.vpc_id
  tier               = var.sql_tier
  availability_type  = var.sql_availability_type
  disk_size          = var.sql_disk_size
  database_name      = var.sql_database_name
  username           = var.sql_user_name
  password           = var.sql_password  # From Secret Manager
  deletion_protection = var.deletion_protection
  sql_peering_ready  = module.network.sql_private_ip_range
  terraform_sa_email = var.terraform_sa_email
}

# Secret Manager secrets (depends on APIs and IAM)
module "secrets" {
  source = "../../modules/secrets"
  depends_on = [module.project_services, module.iam]

  secrets_to_create    = var.secrets_to_create
  cognee_api_sa_email  = module.iam.cognee_api_sa_email
}

# Artifact Registry (depends on APIs and IAM)
module "artifact_registry" {
  source = "../../modules/artifact_registry"
  depends_on = [module.project_services, module.iam]

  project_id           = var.project_id
  region               = var.region
  terraform_sa_email   = var.terraform_sa_email
  cognee_api_sa_email  = module.iam.cognee_api_sa_email
}
