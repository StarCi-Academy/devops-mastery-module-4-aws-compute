# providers.tf — terraform block + AWS provider for the SSM Session Manager lab.
# This lesson provisions a REAL EC2 instance in a private subnet (no public IP,
# no port 22) and opens a shell via SSM Session Manager. `terraform fmt/validate/init`
# run offline; `plan/apply` need AWS credentials (see .e2e/agnostic/*-require-creds.md).

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Credentials are resolved in order: env vars (AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY)
# -> shared config (~/.aws/credentials profile) -> IAM role. NEVER hardcode keys here.
provider "aws" {
  region = var.region
}
