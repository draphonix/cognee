output "vpc_id" {
  description = "VPC network ID"
  value       = google_compute_network.vpc.id
}

output "vpc_name" {
  description = "VPC network name"
  value       = google_compute_network.vpc.name
}

output "subnet_id" {
  description = "Primary subnet ID"
  value       = google_compute_subnetwork.primary.id
}

output "pods_range_name" {
  description = "Pods secondary range name"
  value       = google_compute_subnetwork.primary.secondary_ip_range[0].range_name
}

output "services_range_name" {
  description = "Services secondary range name"
  value       = google_compute_subnetwork.primary.secondary_ip_range[1].range_name
}

output "sql_private_ip_range" {
  description = "Cloud SQL private IP range"
  value       = google_compute_global_address.sql_private_ip.address
}

output "https_lb_ip" {
  description = "Global IP for HTTPS Load Balancer"
  value       = var.ingress_mode == "https" ? google_compute_global_address.https_lb_ip[0].address : null
}

output "l4_lb_ip" {
  description = "Regional IP for L4 Load Balancer"
  value       = var.ingress_mode == "l4" ? google_compute_address.l4_lb_ip[0].address : null
}
