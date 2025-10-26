terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

# Google Service Account for Cognee API
resource "google_service_account" "cognee_api" {
  account_id   = "${var.environment}-cognee-api"
  display_name = "Cognee API Service Account"
  description  = "Service account for Cognee API workloads"
}

# IAM bindings for the service account
resource "google_project_iam_member" "cognee_api_roles" {
  for_each = toset(var.cognee_api_roles)

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.cognee_api.email}"
}

# Workload Identity binding
resource "google_service_account_iam_member" "cognee_api_workload_identity" {
  service_account_id = google_service_account.cognee_api.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${var.k8s_namespace}/${var.k8s_service_account}]"

  # Note: This may fail if GKE cluster hasn't created the identity pool yet
  # The module dependency ordering should handle this
}

# Terraform service account (if not already created)
resource "google_service_account" "terraform" {
  count = var.create_terraform_sa ? 1 : 0

  account_id   = "terraform"
  display_name = "Terraform Service Account"
  description  = "Service account for Terraform deployments"
}

resource "google_project_iam_member" "terraform_roles" {
  for_each = var.create_terraform_sa ? toset(var.terraform_roles) : toset([])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.terraform[0].email}"
}
