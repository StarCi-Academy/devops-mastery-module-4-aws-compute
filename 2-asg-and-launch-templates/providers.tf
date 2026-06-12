# providers.tf — terraform block + AWS provider for the ASG & Launch Template lab.
# This lesson provisions a REAL Auto Scaling Group: a versioned launch template,
# an ASG spread across the default-VPC subnets, a target-tracking scaling policy,
# a terminating lifecycle hook (graceful drain), and a rolling instance-refresh
# config. `terraform fmt/validate/init` run offline; `plan/apply` need AWS
# credentials (see .e2e/agnostic/*-require-creds.md).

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
