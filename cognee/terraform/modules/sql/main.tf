terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

# Cloud SQL PostgreSQL instance
resource "google_sql_database_instance" "postgres" {
  name             = "${var.environment}-sql-instance"
  region           = var.region
  database_version = "POSTGRES_15"
  deletion_protection = var.deletion_protection

  settings {
    tier              = var.tier
    availability_type = var.availability_type
    disk_type         = "PD_SSD"
    disk_size         = var.disk_size

    backup_configuration {
      enabled                        = true
      start_time                     = "02:00"
      location                       = var.region
      transaction_log_retention_days = 7
      backup_retention_settings {
        retained_backups = 7
        retention_unit   = "COUNT"
      }
    }

    ip_configuration {
      ipv4_enabled    = false
      private_network = var.vpc_id
    }

    database_flags {
      name  = "max_connections"
      value = "200"
    }

    # Note: shared_preload_libraries must be set at instance creation
    # and requires instance restart. We'll handle this separately.
    # database_flags {
    #   name  = "shared_preload_libraries"
    #   value = "pg_stat_statements,pg_buffercache"
    # }

    maintenance_window {
      day          = 6  # Saturday
      hour         = 2
      update_track = "stable"
    }

    insights_config {
      query_insights_enabled  = true
      query_string_length     = 1024
      record_application_tags = true
      record_client_address   = true
    }
  }

  depends_on = [var.sql_peering_ready]
}

# Database
resource "google_sql_database" "cognee_db" {
  name     = var.database_name
  instance = google_sql_database_instance.postgres.name
}

# User
resource "google_sql_user" "cognee_user" {
  name     = var.username
  instance = google_sql_database_instance.postgres.name
  password = var.password  # This should come from Secret Manager
  type     = "BUILT_IN"
}

# Grant cloudsqlsuperuser role for pgvector extension installation
resource "google_project_iam_member" "sql_client" {
  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = "serviceAccount:${var.terraform_sa_email}"
}

# Note: pgvector extension will be installed via database migration script
# This requires superuser privileges during initial setup
