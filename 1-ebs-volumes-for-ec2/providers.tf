# providers.tf — terraform block + AWS provider for the EBS-for-EC2 lab.
# This lesson provisions REAL AWS block storage (EBS volumes, an attachment,
# a snapshot, and the account-wide default-encryption switch) attached to one
# small EC2 instance. `terraform fmt/validate/init` run offline; `plan/apply`
# need AWS credentials (see .e2e/agnostic/*-require-creds.md).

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
