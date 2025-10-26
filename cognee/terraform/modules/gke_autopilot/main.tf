terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

# GKE Autopilot Cluster
resource "google_container_cluster" "autopilot" {
  name             = "${var.environment}-cluster"
  location         = var.region
  node_locations   = var.zones
  enable_autopilot = true

  # Networking
  network    = var.vpc_id
  subnetwork = var.subnet_id

  ip_allocation_policy {
    cluster_secondary_range_name  = var.pods_range_name
    services_secondary_range_name = var.services_range_name
  }

  # Control plane
  private_cluster_config {
    enable_private_endpoint = false  # Public endpoint with authorized networks
    enable_private_nodes    = true
    master_ipv4_cidr_block  = "172.16.0.0/28"
  }

  master_authorized_networks_config {
    dynamic "cidr_blocks" {
      for_each = var.authorized_networks
      content {
        cidr_block   = cidr_blocks.value
        display_name = "authorized-${cidr_blocks.key}"
      }
    }
  }

  # Security - Binary Authorization not available in Autopilot
  # enable_binary_authorization = true  # Not supported in Autopilot
  # enable_shielded_nodes = true        # Enabled by default in Autopilot, conflicts with enable_autopilot

  # Workload Identity
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Release channel
  release_channel {
    channel = "REGULAR"
  }

  # Monitoring
  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
  }

  # Maintenance - Use default maintenance window to avoid policy conflicts
  # maintenance_policy {
  #   recurring_window {
  #     start_time = "2025-01-01T02:00:00Z"
  #     end_time   = "2025-01-01T06:00:00Z"
  #     recurrence = "FREQ=WEEKLY;BYDAY=SA"
  #   }
  # }

  # Deletion protection
  deletion_protection = var.deletion_protection
}

# Kubernetes provider configuration
data "google_client_config" "default" {}

provider "kubernetes" {
  host                   = "https://${google_container_cluster.autopilot.endpoint}"
  token                  = data.google_client_config.default.access_token
  cluster_ca_certificate = base64decode(google_container_cluster.autopilot.master_auth[0].cluster_ca_certificate)
}
