# providers.tf — terraform block + AWS provider for the EC2 + AMI lab.
# This lesson provisions REAL AWS compute (one EC2 instance and a custom AMI
# baked from it). `terraform fmt/validate/init` run offline; `plan/apply` need
# AWS credentials (see .e2e/agnostic/flow-3-apply-done.md and friends).

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Credentials are read in order: env vars (AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY)
# -> shared config (~/.aws/credentials profile) -> IAM role. NEVER hardcode keys here.
provider "aws" {
  region = var.region
}
