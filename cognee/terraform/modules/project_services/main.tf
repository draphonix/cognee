terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

# Enable required GCP APIs
resource "google_project_service" "apis" {
  for_each = toset(var.apis_to_enable)

  service                    = each.value
  disable_dependent_services = false
  disable_on_destroy         = false
}

# Wait for APIs to be enabled (longer wait time for propagation)
resource "time_sleep" "wait_for_apis" {
  depends_on = [google_project_service.apis]

  create_duration = "120s"  # Increased from 30s to 2 minutes
}
