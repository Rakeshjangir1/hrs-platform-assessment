############################################
# Platform add-ons (run on the "system" node group)
############################################
locals {
  system_tolerations = [{
    key      = "node-role"
    operator = "Equal"
    value    = "system"
    effect   = "NoSchedule"
  }]
  system_node_selector = { "node-role" = "system" }
}

# Ingress controller behind an AWS NLB
resource "helm_release" "ingress_nginx" {
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  version          = "4.11.2"
  namespace        = "ingress-nginx"
  create_namespace = true

  values = [yamlencode({
    controller = {
      replicaCount = 3
      tolerations  = local.system_tolerations
      nodeSelector = local.system_node_selector
      service = {
        annotations = {
          "service.beta.kubernetes.io/aws-load-balancer-type"   = "nlb"
          "service.beta.kubernetes.io/aws-load-balancer-scheme" = "internet-facing"
        }
      }
      metrics = { enabled = true }
    }
  })]

  depends_on = [module.eks]
}

# Argo CD for GitOps deployments
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "7.6.8"
  namespace        = "argocd"
  create_namespace = true

  values = [yamlencode({
    global = {
      tolerations  = local.system_tolerations
      nodeSelector = local.system_node_selector
    }
    configs = {
      params = { "server.insecure" = true } # TLS ends at the ingress
    }
  })]

  depends_on = [module.eks]
}

# Cluster Autoscaler (plan: replace with Karpenter when we pass ~30 teams)
module "cluster_autoscaler_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.44"

  role_name                        = "${local.name}-cluster-autoscaler"
  attach_cluster_autoscaler_policy = true
  cluster_autoscaler_cluster_names = [module.eks.cluster_name]

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:cluster-autoscaler"]
    }
  }
}

resource "helm_release" "cluster_autoscaler" {
  name       = "cluster-autoscaler"
  repository = "https://kubernetes.github.io/autoscaler"
  chart      = "cluster-autoscaler"
  version    = "9.37.0"
  namespace  = "kube-system"

  values = [yamlencode({
    autoDiscovery = { clusterName = module.eks.cluster_name }
    awsRegion     = var.region
    rbac = {
      serviceAccount = {
        name        = "cluster-autoscaler"
        annotations = { "eks.amazonaws.com/role-arn" = module.cluster_autoscaler_irsa.iam_role_arn }
      }
    }
    tolerations  = local.system_tolerations
    nodeSelector = local.system_node_selector
  })]

  depends_on = [module.eks]
}
