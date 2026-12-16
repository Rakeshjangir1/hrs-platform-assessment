output "namespace" {
  value = kubernetes_namespace.this.metadata[0].name
}

output "app_role_arn" {
  value = module.app_irsa.iam_role_arn
}
