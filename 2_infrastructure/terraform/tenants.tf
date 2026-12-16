############################################
# One module call per team. Adding team 21..50 = one more entry in var.teams.
############################################
module "tenant" {
  source   = "./modules/tenant"
  for_each = var.teams

  team_name         = each.key
  cpu_quota         = each.value.cpu_quota
  memory_quota      = each.value.memory_quota
  pod_quota         = each.value.pod_quota
  oidc_provider_arn = module.eks.oidc_provider_arn
  artifacts_bucket  = aws_s3_bucket.artifacts.arn
  region            = var.region
  account_id        = data.aws_caller_identity.current.account_id
  name_prefix       = local.name

  depends_on = [module.eks]
}
