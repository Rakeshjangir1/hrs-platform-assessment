locals {
  name = "${var.project}-${var.environment}"
  azs  = ["${var.region}a", "${var.region}b", "${var.region}c"]

  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

data "aws_caller_identity" "current" {}
