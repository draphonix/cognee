output "secret_ids" {
  description = "Map of secret IDs to their full resource names"
  value       = { for k, v in google_secret_manager_secret.secrets : k => v.id }
}

output "secret_versions" {
  description = "Map of secret IDs to their latest version names"
  value       = { for k, v in google_secret_manager_secret_version.secret_versions : k => v.name }
}
