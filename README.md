# HRS Group - Platform Engineer Technical Assessment

Author: Rakesh Jangir

This repo has my solution for the multi-tenant application platform task.
The idea is simple: one shared platform on AWS where every engineering team gets its own safe space to build, deploy and monitor their apps, without affecting other teams.

## What is inside

| Folder | What it has |
|---|---|
| `1_platform_design/` | Architecture document, diagram, multi-tenancy model, scaling plan, cost estimate, trade-offs, DR |
| `2_infrastructure/` | Terraform for VPC, EKS, team namespaces with isolation, RBAC and IAM, RDS, S3, ECR, CI/CD access, plus a sample pipeline |
| `3_observability/` | OpenTelemetry Collector setup sending data to New Relic, tenant tagging, SLIs/SLOs, dashboard and alert definitions |

## Quick view of the design

- **One EKS cluster** in `eu-central-1`, spread over 3 Availability Zones.
- **One namespace per team**, created from a small Terraform module. Adding a new team is one entry in a list.
- Each team gets: resource quota, default limits, default-deny network policy, its own Kubernetes role, its own IAM role (IRSA), its own ECR repo, its own S3 prefix and its own CI role.
- **CI/CD:** GitHub Actions builds and pushes images to ECR using OIDC (no long-lived keys). Argo CD deploys to the team namespace from Git.
- **Observability:** OpenTelemetry Collector on every node, every metric/log/trace tagged with `tenant`, exported to New Relic over OTLP.

Full details are in [`1_platform_design/architecture.md`](1_platform_design/architecture.md).

## How to run

Steps are in [`2_infrastructure/README.md`](2_infrastructure/README.md) and [`3_observability/README.md`](3_observability/README.md).

Short version:

```bash
cd 2_infrastructure/terraform
cp terraform.tfvars.example terraform.tfvars   # edit values
terraform init
terraform plan
terraform apply
```

Note: `terraform apply` creates real AWS resources that cost money. For review, `terraform validate` and `terraform plan` are enough.

## Note on tools

I used an AI assistant to speed up drafting parts of the code and docs. The design choices are mine, and I reviewed and can explain every part.
