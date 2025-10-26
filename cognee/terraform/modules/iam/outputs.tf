output "cognee_api_sa_email" {
  description = "Cognee API service account email"
  value       = google_service_account.cognee_api.email
}

output "terraform_sa_email" {
  description = "Terraform service account email"
  value       = var.create_terraform_sa ? google_service_account.terraform[0].email : null
}

output "workload_identity_member" {
  description = "Workload Identity member"
  value       = google_service_account_iam_member.cognee_api_workload_identity.member
}
