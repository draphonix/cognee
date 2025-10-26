variable "environment" {
  description = "Environment name (prod, staging)"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR for VPC primary subnet"
  type        = string
}

variable "pods_cidr" {
  description = "CIDR for GKE pods"
  type        = string
}

variable "services_cidr" {
  description = "CIDR for GKE services"
  type        = string
}

variable "ingress_mode" {
  description = "Ingress mode: l4 or https"
  type        = string
  default     = "l4"
}

variable "allowed_source_ips" {
  description = "Allowed source IP ranges for ingress"
  type        = list(string)
  default     = []
}
