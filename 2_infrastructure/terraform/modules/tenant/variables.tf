variable "team_name" {
  type = string
}

variable "cpu_quota" {
  type = string
}

variable "memory_quota" {
  type = string
}

variable "pod_quota" {
  type = number
}

variable "oidc_provider_arn" {
  type = string
}

variable "artifacts_bucket" {
  description = "ARN of the shared artifacts bucket"
  type        = string
}

variable "region" {
  type = string
}

variable "account_id" {
  type = string
}

variable "name_prefix" {
  type = string
}
