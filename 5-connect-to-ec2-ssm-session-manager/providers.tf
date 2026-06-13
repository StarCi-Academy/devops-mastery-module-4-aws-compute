# providers.tf — terraform block + AWS provider cho lab SSM Session Manager.
# Lesson nay provision EC2 THAT trong private subnet (khong public IP, khong port 22)
# va vao shell qua SSM Session Manager. `terraform fmt/validate/init` chay offline;
# `plan/apply` can AWS credentials (xem .e2e/agnostic/*-require-creds.md).

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Credentials doc theo thu tu: env vars (AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY)
# -> shared config (~/.aws/credentials profile) -> IAM role. KHONG hardcode key o day.
provider "aws" {
  region = var.region
}
