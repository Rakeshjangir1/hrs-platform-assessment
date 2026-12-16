variable "region" {
  description = "AWS region"
  type        = string
  default     = "eu-central-1"
}

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "prod"
}

variable "project" {
  description = "Short name used in resource names"
  type        = string
  default     = "hrs-platform"
}

variable "vpc_cidr" {
  description = "VPC CIDR range"
  type        = string
  default     = "10.0.0.0/16"
}

variable "cluster_version" {
  description = "EKS Kubernetes version"
  type        = string
  default     = "1.30"
}

variable "github_org" {
  description = "GitHub organisation that owns the team repos (used in OIDC trust)"
  type        = string
  default     = "hrs-group"
}

variable "platform_admin_role_arn" {
  description = "IAM role of the platform team that gets cluster admin"
  type        = string
}

variable "teams" {
  description = <<-EOT
    One entry per engineering team. Adding a team = adding one block here.
    cpu/memory are quota totals for the team namespace.
  EOT
  type = map(object({
    iam_role_arn = string        # IAM role (SSO) used by the team's engineers
    github_repos = list(string)  # repos allowed to push images for this team
    cpu_quota    = string
    memory_quota = string
    pod_quota    = number
  }))
}
