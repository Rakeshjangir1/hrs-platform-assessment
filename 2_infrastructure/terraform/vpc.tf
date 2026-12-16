# VPC across 3 AZs.
# public   = load balancers only
# private  = EKS nodes and pods
# database = RDS, no route to internet
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.13"

  name = local.name
  cidr = var.vpc_cidr
  azs  = local.azs

  public_subnets   = ["10.0.0.0/22", "10.0.4.0/22", "10.0.8.0/22"]
  private_subnets  = ["10.0.32.0/19", "10.0.64.0/19", "10.0.96.0/19"]
  database_subnets = ["10.0.12.0/24", "10.0.13.0/24", "10.0.14.0/24"]

  create_database_subnet_group = true

  enable_nat_gateway     = true
  single_nat_gateway     = var.environment != "prod" # 1 NAT in dev/staging to save cost
  one_nat_gateway_per_az = var.environment == "prod"

  enable_dns_hostnames = true
  enable_dns_support   = true

  enable_flow_log                      = true
  create_flow_log_cloudwatch_log_group = true
  create_flow_log_cloudwatch_iam_role  = true

  # Tags so the AWS Load Balancer Controller finds the right subnets
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }
}
