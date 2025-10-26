terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

# Secret Manager secrets
resource "google_secret_manager_secret" "secrets" {
  for_each = toset(var.secrets_to_create)

  secret_id = each.value

  replication {
    auto {}
  }
}

# Secret versions with initial values (these should be updated with actual values)
resource "google_secret_manager_secret_version" "secret_versions" {
  for_each = toset(var.secrets_to_create)

  secret      = google_secret_manager_secret.secrets[each.value].id
  secret_data = "PLACEHOLDER_VALUE_UPDATE_MANUALLY"  # Update with actual values
}

# IAM policy to allow access from Cognee API service account
resource "google_secret_manager_secret_iam_member" "cognee_api_secret_access" {
  for_each = toset(var.secrets_to_create)

  secret_id = google_secret_manager_secret.secrets[each.value].id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${var.cognee_api_sa_email}"
}
