output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "rds_endpoint" {
  value = module.rds.db_instance_endpoint
}

output "artifacts_bucket" {
  value = aws_s3_bucket.artifacts.bucket
}

output "team_ecr_repos" {
  value = { for k, r in aws_ecr_repository.team : k => r.repository_url }
}

output "team_ci_roles" {
  description = "Role ARN to put in each team's GitHub Actions workflow"
  value       = { for k, r in aws_iam_role.github_ci : k => r.arn }
}

output "team_app_roles" {
  description = "IRSA role used by each team's apps"
  value       = { for k, m in module.tenant : k => m.app_role_arn }
}
