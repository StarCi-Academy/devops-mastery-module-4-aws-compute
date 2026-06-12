# providers.tf — terraform block + AWS provider for the ELB/ALB/NLB lab.
# This lesson provisions REAL AWS load balancers: one internet-facing ALB
# (application, L7) with two target groups + a path-based listener rule, plus
# one NLB (network, L4) with a TCP target group that preserves the client IP.
# `terraform fmt/validate/init` run offline; `plan/apply` need AWS credentials
# (see .e2e/agnostic/*-require-creds.md).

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
