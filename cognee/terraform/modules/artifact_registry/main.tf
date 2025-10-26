terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

# Artifact Registry repository for Docker images
resource "google_artifact_registry_repository" "cognee" {
  location      = var.region
  repository_id = "cognee"
  description   = "Docker repository for Cognee images"
  format        = "DOCKER"

  docker_config {
    immutable_tags = false
  }
}

# IAM policy to allow access from Terraform/CI service account
resource "google_artifact_registry_repository_iam_member" "terraform_push" {
  repository = google_artifact_registry_repository.cognee.name
  location   = var.region
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${var.terraform_sa_email}"
}

# Allow GKE to pull images
resource "google_artifact_registry_repository_iam_member" "gke_pull" {
  repository = google_artifact_registry_repository.cognee.name
  location   = var.region
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${var.cognee_api_sa_email}"
}
