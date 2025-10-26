output "enabled_apis" {
  description = "List of enabled APIs"
  value       = [for api in google_project_service.apis : api.service]
}

output "apis_ready" {
  description = "Whether all APIs are enabled and ready"
  value       = time_sleep.wait_for_apis.id != "" ? true : false
}
