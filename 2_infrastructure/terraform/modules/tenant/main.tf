locals {
  ns = "team-${var.team_name}"
}

############################################
# Namespace with Pod Security "restricted"
############################################
resource "kubernetes_namespace" "this" {
  metadata {
    name = local.ns
    labels = {
      "tenant"                                     = var.team_name
      "pod-security.kubernetes.io/enforce"         = "restricted"
      "pod-security.kubernetes.io/enforce-version" = "latest"
    }
  }
}

############################################
# Resource limits: one team cannot take the whole cluster
############################################
resource "kubernetes_resource_quota" "this" {
  metadata {
    name      = "team-quota"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"           = var.cpu_quota
      "requests.memory"        = var.memory_quota
      "limits.cpu"             = var.cpu_quota
      "limits.memory"          = var.memory_quota
      "pods"                   = var.pod_quota
      "services.loadbalancers" = 0 # traffic must come through the shared ingress
      "persistentvolumeclaims" = 20
    }
  }
}

resource "kubernetes_limit_range" "this" {
  metadata {
    name      = "default-limits"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    limit {
      type = "Container"
      default = {
        cpu    = "500m"
        memory = "512Mi"
      }
      default_request = {
        cpu    = "100m"
        memory = "128Mi"
      }
    }
  }
}

############################################
# Network isolation
############################################
# 1. Deny everything by default
resource "kubernetes_network_policy" "default_deny" {
  metadata {
    name      = "default-deny-all"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]
  }
}

# 2. Allow pods in the same namespace to talk to each other
resource "kubernetes_network_policy" "allow_same_namespace" {
  metadata {
    name      = "allow-same-namespace"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]
    ingress {
      from {
        pod_selector {}
      }
    }
    egress {
      to {
        pod_selector {}
      }
    }
  }
}

# 3. Allow traffic from the ingress controller and from monitoring
resource "kubernetes_network_policy" "allow_platform_ingress" {
  metadata {
    name      = "allow-from-platform"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Ingress"]
    ingress {
      from {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "ingress-nginx" }
        }
      }
      from {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "observability" }
        }
      }
    }
  }
}

# 4. Allow DNS, the OTel collector, and outbound HTTPS / PostgreSQL
resource "kubernetes_network_policy" "allow_egress" {
  metadata {
    name      = "allow-egress-basics"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Egress"]

    egress {
      to {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "kube-system" }
        }
      }
      ports {
        port     = "53"
        protocol = "UDP"
      }
      ports {
        port     = "53"
        protocol = "TCP"
      }
    }

    egress {
      to {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "observability" }
        }
      }
      ports {
        port     = "4317"
        protocol = "TCP"
      }
      ports {
        port     = "4318"
        protocol = "TCP"
      }
    }

    # AWS APIs (S3, Secrets Manager) and RDS
    egress {
      to {
        ip_block {
          cidr   = "0.0.0.0/0"
          except = ["169.254.169.254/32"] # block node metadata endpoint
        }
      }
      ports {
        port     = "443"
        protocol = "TCP"
      }
      ports {
        port     = "5432"
        protocol = "TCP"
      }
    }
  }
}

############################################
# Kubernetes RBAC: team engineers can manage apps only in their namespace
############################################
resource "kubernetes_role" "team_dev" {
  metadata {
    name      = "team-developer"
    namespace = kubernetes_namespace.this.metadata[0].name
  }

  rule {
    api_groups = ["", "apps", "batch", "autoscaling", "networking.k8s.io"]
    resources = [
      "pods", "pods/log", "pods/exec", "services", "configmaps", "persistentvolumeclaims",
      "deployments", "statefulsets", "replicasets", "jobs", "cronjobs",
      "horizontalpodautoscalers", "ingresses",
    ]
    verbs = ["get", "list", "watch", "create", "update", "patch", "delete"]
  }

  # read only on secrets, quota and events (secrets themselves come from Secrets Manager)
  rule {
    api_groups = [""]
    resources  = ["secrets", "resourcequotas", "limitranges", "events"]
    verbs      = ["get", "list", "watch"]
  }
}

resource "kubernetes_role_binding" "team_dev" {
  metadata {
    name      = "team-developer"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role.team_dev.metadata[0].name
  }
  subject {
    kind      = "Group"
    name      = "team-${var.team_name}-devs" # mapped from the team IAM role in eks.tf
    api_group = "rbac.authorization.k8s.io"
  }
}

############################################
# IRSA: AWS permissions for the team's apps
# Only its own S3 prefix and its own secrets.
############################################
data "aws_iam_policy_document" "app" {
  statement {
    sid       = "OwnS3Prefix"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.artifacts_bucket}/${var.team_name}/*"]
  }

  statement {
    sid       = "ListOwnPrefix"
    actions   = ["s3:ListBucket"]
    resources = [var.artifacts_bucket]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${var.team_name}/*"]
    }
  }

  statement {
    sid       = "OwnSecrets"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = ["arn:aws:secretsmanager:${var.region}:${var.account_id}:secret:/platform/${var.team_name}/*"]
  }
}

resource "aws_iam_policy" "app" {
  name   = "${var.name_prefix}-${var.team_name}-app"
  policy = data.aws_iam_policy_document.app.json
}

module "app_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.44"

  role_name = "${var.name_prefix}-${var.team_name}-app"
  role_policy_arns = {
    app = aws_iam_policy.app.arn
  }

  oidc_providers = {
    main = {
      provider_arn               = var.oidc_provider_arn
      namespace_service_accounts = ["${local.ns}:app"]
    }
  }
}

resource "kubernetes_service_account" "app" {
  metadata {
    name      = "app"
    namespace = kubernetes_namespace.this.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = module.app_irsa.iam_role_arn
    }
  }
}
