output "repository_id" {
  description = "Artifact Registry repository ID"
  value       = google_artifact_registry_repository.cognee.repository_id
}

output "repository_url" {
  description = "Artifact Registry repository URL"
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/cognee"
}

output "repository_name" {
  description = "Full repository name"
  value       = google_artifact_registry_repository.cognee.name
}
