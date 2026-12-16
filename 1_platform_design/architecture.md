# Platform Design: Multi-Tenant Application Platform

## 1. Goal

Build one shared platform for **20+ teams (250+ engineers)** that can grow to **50+ teams** without redesign.

Every team should be able to:
- deploy their apps on their own, many times a day
- not break or slow down other teams
- see their own metrics, logs and traces

The platform team should be able to:
- add a new team in minutes
- control cost and security from one place

## 2. High level architecture

![Architecture](architecture.png)

Main parts:

| Layer | What I use | Why |
|---|---|---|
| Network | 1 VPC, 3 AZs, public + private + database subnets | Apps and DBs stay private. Only the load balancer is public. |
| Compute | Amazon EKS (one shared cluster) | Strong multi-tenancy tools (namespaces, RBAC, network policies, quotas). Standard skill in the market. |
| Nodes | Managed node groups: `system` (platform tools) and `apps` (team workloads), with autoscaling | Platform tools never fight with team apps for CPU. |
| Ingress | AWS Load Balancer + ingress-nginx | One entry point, each team gets its own host/path rules. |
| CI | GitHub Actions + GitHub OIDC to AWS | No static AWS keys. Each team can only push to its own ECR repo. |
| CD | Argo CD (GitOps) | Git is the source of truth. Easy rollback. Each team limited to its own namespace through Argo CD projects. |
| Images | Amazon ECR, one repo per team, scan on push | Clear ownership, vulnerability scanning. |
| Database | Amazon RDS PostgreSQL, Multi-AZ, shared instance, one database and user per team | Lower cost at 20 teams. Big teams can move to a dedicated instance later. |
| Storage | S3 bucket for artifacts, one prefix per team | IAM policy limits each team to its own prefix. |
| Secrets | AWS Secrets Manager, read by IRSA role of the team | No secrets in Git. |
| Observability | OpenTelemetry Collector to New Relic | Vendor neutral collection, tenant tag on all data. |

## 3. Multi-tenancy and security model

I use **namespace per team** ("soft multi-tenancy") on a shared cluster. For 20 to 50 internal teams this gives good isolation at a sane cost.

Isolation is done in layers:

| Layer | How it is isolated |
|---|---|
| Access (who) | EKS access entries map each team's IAM role to a Kubernetes group. That group gets a `Role` only inside its own namespace. No team gets cluster-admin. |
| Resources (how much) | `ResourceQuota` per namespace (CPU, memory, pods, services, PVCs) and `LimitRange` for default requests/limits. One team cannot eat the whole cluster. |
| Network (who can talk) | Default **deny all** `NetworkPolicy` in each namespace. Allowed: traffic inside the same namespace, traffic from the ingress controller, DNS. Cross-team calls must be allowed on purpose. |
| AWS access | Each team has its own IAM role through IRSA. It can only read its own S3 prefix and its own secrets path (`/platform/<team>/*`). |
| CI access | Each team's GitHub repo gets its own OIDC role. It can only push to that team's ECR repo. |
| CD access | Argo CD `AppProject` per team: allowed source repos + only its own namespace as destination. |
| Workload security | Pod Security Admission `restricted` level on team namespaces (no root, no privileged pods, no host path). |
| Data | RDS: separate database and user per team, password in Secrets Manager. S3: per-team prefix. Encryption at rest (KMS) on RDS, S3, EBS. TLS in transit. |
| Audit | EKS control plane logs (audit, authenticator) to CloudWatch. CloudTrail on the account. |

**When to give a team harder isolation:** teams with very sensitive data (for example payments) can get their own node group (taints and tolerations), their own RDS instance, or in the end their own cluster or AWS account. The Terraform module is ready for that, it is a config change, not a redesign.

## 4. Scaling plan (20 to 50+ teams)

| Area | At 20 teams | At 50+ teams |
|---|---|---|
| Team onboarding | One entry in `teams` map in Terraform | Same. Can be moved to a self-service PR template. |
| Nodes | Managed node groups with Cluster Autoscaler | Move to **Karpenter** for faster and cheaper node scaling, mix of Spot and On-Demand |
| Cluster | 1 shared cluster | Still 1 cluster per environment (EKS handles thousands of pods). If needed, split by business unit into 2 to 3 clusters, managed by the same Terraform modules |
| IP addresses | /16 VPC, /19 private subnets | Enough for about 24k pod IPs. If needed add a secondary CIDR for pods |
| Database | 1 shared Multi-AZ RDS | Bigger instance class, read replicas, or dedicated instances for heavy teams |
| CI/CD | GitHub Actions runners (GitHub hosted) | Self-hosted runners on EKS (actions-runner-controller) to cut cost and speed up builds |
| Argo CD | Single instance | HA mode with sharded controllers |
| Observability | 1 collector gateway | Scale gateway replicas with HPA, sampling for traces |

Environments: the same code is used for `dev`, `staging` and `prod` with different `tfvars` files and separate Terraform state.

## 5. Cost estimate (AWS eu-central-1, per month, prod)

Rough numbers using on-demand prices for Frankfurt. Real numbers should be checked in the AWS Pricing Calculator before approval.

| Item | Size | Approx USD / month |
|---|---|---|
| EKS control plane | 1 cluster | 73 |
| System node group | 3 x m6i.large | 290 |
| App node group | 8 x m6i.xlarge (avg, autoscaling 6 to 20) | 1,340 |
| NAT Gateways | 3 (one per AZ) + data | 180 |
| Application Load Balancer | 1 + LCU | 40 |
| RDS PostgreSQL | db.r6g.large Multi-AZ + 200 GB gp3 | 470 |
| S3 + ECR | about 1 TB + transfer | 60 |
| CloudWatch (control plane logs) | | 50 |
| Secrets Manager, KMS | | 30 |
| **Total (about)** | | **2,500 USD / month** |

New Relic: the first 100 GB/month of data is free, then billed per GB. With sampling and filters I would target under 500 GB/month.

**Cost saving ideas**
- Karpenter with **Spot** for stateless team workloads (about 50 to 70% cheaper on those nodes).
- **Graviton** (arm64) nodes and RDS, about 20% cheaper for the same power.
- Savings Plans for the base load after 2 to 3 months of real usage.
- Quotas per team plus a cost dashboard per namespace (Kubecost or OpenCost) so teams see their own spend.
- One NAT gateway in dev/staging instead of three.

## 6. Key design trade-offs

| Decision | Why | What I give up |
|---|---|---|
| EKS over ECS | Better isolation tools (namespaces, RBAC, network policy, quotas), GitOps support, portable | More moving parts to run |
| Shared cluster over cluster per team | Much cheaper, one place to patch and upgrade | Isolation is "soft", a cluster bug can affect all teams |
| Shared RDS over DB per team | Lower cost at start | Noisy neighbour risk, so heavy teams move out |
| Argo CD (pull) over pushing from CI | Cluster does not need to open to CI, easy drift detection and rollback | One more system to run |
| GitHub OIDC over IAM user keys | No secrets to rotate or leak | Needs correct trust policy per repo |
| Managed node groups now, Karpenter later | Simple to start and explain | Slower scaling until Karpenter is added |

## 7. Disaster recovery

- **AZ failure:** nodes, NAT, RDS (Multi-AZ) and load balancer are spread over 3 AZs. Pods are spread with topology spread constraints.
- **RDS:** automated backups (7 days in prod), point in time restore, cross region snapshot copy to `eu-west-1`.
- **S3:** versioning on, cross region replication for critical prefixes.
- **Cluster loss:** cluster is fully rebuilt from Terraform, apps are re-synced by Argo CD from Git. Velero backups for any stateful objects.
- **Targets:** RPO 15 minutes, RTO 2 hours for full region rebuild.
