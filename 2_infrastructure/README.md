# Infrastructure (Terraform)

## Layout

```
terraform/
  versions.tf      providers + S3 remote state
  providers.tf     aws, kubernetes, helm
  variables.tf     inputs, including the teams map
  vpc.tf           VPC, 3 AZs, public / private / database subnets, flow logs
  eks.tf           EKS cluster, node groups, add-ons, access entries (who can log in)
  storage.tf       RDS PostgreSQL, S3 artifacts bucket, ECR repo per team
  cicd.tf          GitHub OIDC provider + CI role per team
  addons.tf        ingress-nginx, Argo CD, Cluster Autoscaler
  tenants.tf       calls the tenant module once per team
  modules/tenant/  namespace, quota, limits, network policies, RBAC, IRSA role
ci-cd/
  github-actions-team-app.yml       sample team pipeline
  argocd-appproject-template.yaml   per-team Argo CD project
```

## What each team gets (modules/tenant)

| Item | Purpose |
|---|---|
| Namespace `team-<name>` with Pod Security `restricted` | No root or privileged pods |
| ResourceQuota + LimitRange | Fair share of CPU / memory / pods, no own LoadBalancers |
| NetworkPolicies | Deny all by default, allow same namespace, ingress controller, monitoring, DNS, HTTPS and PostgreSQL out |
| Role + RoleBinding | Team group can manage apps only in its namespace |
| IRSA role + `app` service account | Own S3 prefix and own secrets only |
| ECR repo + CI role (in root) | Push only to own repo, only from own GitHub repos on `main` |

## Prerequisites

- Terraform >= 1.6, AWS CLI v2, kubectl, helm
- An S3 bucket and DynamoDB table for state (names in `versions.tf`)
- IAM roles for the platform admins and each team (usually from AWS SSO)

## Deploy

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # fill real account IDs and roles
terraform init
terraform fmt -check
terraform validate
terraform plan -out tfplan
terraform apply tfplan

aws eks update-kubeconfig --name hrs-platform-prod --region eu-central-1
kubectl get ns -l tenant
```

## Onboard a new team

1. Add a block to `teams` in `terraform.tfvars`.
2. `terraform apply` creates the namespace, guardrails, roles, ECR repo and CI role.
3. Apply `ci-cd/argocd-appproject-template.yaml` with the team name.
4. The team copies `ci-cd/github-actions-team-app.yml` into its repo and sets the role ARN from `terraform output team_ci_roles`.

## Security practices used

- No static AWS keys anywhere (GitHub OIDC for CI, IRSA for apps)
- Least privilege per team (own ECR repo, own S3 prefix, own secrets path, own namespace)
- Default deny network policy, Pod Security `restricted`, node metadata endpoint blocked from team pods
- KMS encryption for EKS secrets, RDS, S3, ECR
- RDS in database subnets, reachable only from EKS nodes, master password managed by Secrets Manager
- EKS audit logs, VPC flow logs
- Image scanning in ECR and in CI (Trivy), immutable image tags
