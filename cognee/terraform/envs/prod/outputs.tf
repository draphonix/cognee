# Network outputs
output "vpc_id" {
  description = "VPC ID"
  value       = module.network.vpc_id
}

output "l4_lb_ip" {
  description = "L4 Load Balancer IP"
  value       = module.network.l4_lb_ip
}

output "https_lb_ip" {
  description = "HTTPS Load Balancer IP"
  value       = module.network.https_lb_ip
}

# GKE outputs
output "gke_cluster_name" {
  description = "GKE cluster name"
  value       = module.gke_autopilot.cluster_name
}

output "gke_cluster_endpoint" {
  description = "GKE cluster endpoint"
  value       = module.gke_autopilot.cluster_endpoint
}

# Cloud SQL outputs
output "sql_instance_name" {
  description = "Cloud SQL instance name"
  value       = module.sql.instance_name
}

output "sql_private_ip" {
  description = "Cloud SQL private IP"
  value       = module.sql.private_ip_address
}

output "sql_connection_name" {
  description = "Cloud SQL connection name"
  value       = module.sql.instance_connection_name
}

# IAM outputs
output "cognee_api_sa_email" {
  description = "Cognee API service account email"
  value       = module.iam.cognee_api_sa_email
}

# Artifact Registry outputs
output "artifact_registry_url" {
  description = "Artifact Registry URL"
  value       = module.artifact_registry.repository_url
}

# Secrets outputs
output "secret_ids" {
  description = "Secret Manager secret IDs"
  value       = module.secrets.secret_ids
}
