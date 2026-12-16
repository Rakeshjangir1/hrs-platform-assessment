terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.31"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.14"
    }
  }

  # Remote state. Bucket and lock table are created once, outside this code.
  backend "s3" {
    bucket         = "hrs-platform-tfstate"
    key            = "platform/prod/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "hrs-platform-tflock"
    encrypt        = true
  }
}
