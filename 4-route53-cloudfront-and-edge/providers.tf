# providers.tf — terraform block + AWS provider for the Route 53 + CloudFront
# edge lab. This lesson provisions REAL global edge resources: a Route 53 hosted
# zone, weighted ALIAS records with a health check, a private S3 bucket, an
# Origin Access Control, and a CloudFront distribution.
#
# `terraform fmt/validate/init` run offline; `plan/apply` need AWS credentials
# (see .e2e/agnostic/*-require-creds.md). CloudFront is a GLOBAL service whose
# ACM certificates must live in us-east-1 — but the default certificate used in
# this lab sidesteps that, so a single provider is enough.

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

# Credentials are read in order: env vars (AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY)
# -> shared config (~/.aws/credentials profile) -> IAM role. NEVER hardcode keys here.
provider "aws" {
  region = var.region
}
