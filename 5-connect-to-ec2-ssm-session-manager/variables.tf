# variables.tf — parameterise region, AZ, instance shape va CIDR mang.
variable "region" {
  description = "AWS region the provider calls (e.g. us-east-1, ap-southeast-1)."
  type        = string
  default     = "us-east-1"
}

variable "availability_zone" {
  description = "AZ dat private subnet + instance. Phai cung AZ voi instance va subnet."
  type        = string
  default     = "us-east-1a"
}

variable "instance_type" {
  description = "EC2 instance type. t3.micro la Free Tier eligible (750h/thang trong 12 thang dau)."
  type        = string
  default     = "t3.micro"
}

variable "vpc_cidr" {
  description = "CIDR block cua VPC lab."
  type        = string
  default     = "10.0.0.0/16"
}

variable "private_subnet_cidr" {
  description = "CIDR block cua private subnet — KHONG co route ra Internet Gateway."
  type        = string
  default     = "10.0.1.0/24"
}

variable "demo_public_key" {
  description = "Public key SSH chi de TAO aws_key_pair lam doi chung. Instance KHONG dung key nay."
  type        = string
  default     = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDemoKeyForComparisonOnlyDoNotUseStarciSsmLab demo@starci"
}

variable "lesson" {
  description = "Lesson slug ghi vao tag Lesson de cleanup script loc dung resource nay."
  type        = string
  default     = "5-connect-to-ec2-ssm-session-manager"
}
