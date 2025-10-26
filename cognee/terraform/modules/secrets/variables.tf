variable "secrets_to_create" {
  description = "List of secrets to create in Secret Manager"
  type        = list(string)
  default = [
    "cognee-db-password",
    "cognee-default-user-email",
    "cognee-default-user-password",
    "cognee-openai-api-key",
    "cognee-anthropic-api-key",
    "cognee-sentry-dsn",
  ]
}

variable "cognee_api_sa_email" {
  description = "Cognee API service account email"
  type        = string
}
