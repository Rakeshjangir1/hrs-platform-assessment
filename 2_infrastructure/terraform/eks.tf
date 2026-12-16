module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.24"

  cluster_name    = local.name
  cluster_version = var.cluster_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # API reachable for CI/admins, nodes talk to it privately
  cluster_endpoint_public_access  = true
  cluster_endpoint_private_access = true

  enable_irsa = true

  # Audit and auth logs for security reviews
  cluster_enabled_log_types = ["api", "audit", "authenticator"]

  # Encrypt Kubernetes secrets with KMS
  create_kms_key = true
  cluster_encryption_config = {
    resources = ["secrets"]
  }

  cluster_addons = {
    coredns                = {}
    kube-proxy             = {}
    eks-pod-identity-agent = {}
    vpc-cni = {
      # needed so NetworkPolicy objects are enforced by the VPC CNI
      configuration_values = jsonencode({ enableNetworkPolicy = "true" })
    }
    aws-ebs-csi-driver = {
      service_account_role_arn = module.ebs_csi_irsa.iam_role_arn
    }
  }

  eks_managed_node_groups = {
    # Platform tools only (ingress, argocd, otel). Tainted so team pods do not land here.
    system = {
      instance_types = ["m6i.large"]
      min_size       = 3
      max_size       = 5
      desired_size   = 3
      labels         = { "node-role" = "system" }
      taints = {
        system = {
          key    = "node-role"
          value  = "system"
          effect = "NO_SCHEDULE"
        }
      }
    }

    # Team workloads
    apps = {
      instance_types = ["m6i.xlarge", "m5.xlarge"]
      min_size       = 6
      max_size       = 20
      desired_size   = 6
      labels         = { "node-role" = "apps" }
    }
  }

  # Who can access the cluster. Platform team = admin. Teams = only their namespace (see tenants.tf).
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  access_entries = merge(
    {
      platform_admins = {
        principal_arn = var.platform_admin_role_arn
        policy_associations = {
          admin = {
            policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
            access_scope = { type = "cluster" }
          }
        }
      }
    },
    {
      for team, cfg in var.teams : "team_${team}" => {
        principal_arn     = cfg.iam_role_arn
        kubernetes_groups = ["team-${team}-devs"]
      }
    }
  )
}

module "ebs_csi_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.44"

  role_name             = "${local.name}-ebs-csi"
  attach_ebs_csi_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:ebs-csi-controller-sa"]
    }
  }
}
