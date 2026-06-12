# variables.tf — parameterise region, AZ, instance shape and identity inputs.
variable "region" {
  description = "AWS region the provider calls (e.g. us-east-1, ap-southeast-1)."
  type        = string
  default     = "us-east-1"
}

variable "availability_zone" {
  description = "AZ to start the instance in. Must match the subnet's AZ when subnet_id is set."
  type        = string
  default     = "us-east-1a"
}

variable "instance_type" {
  description = "EC2 instance type. t3.micro is Free Tier eligible (750h/month in the first 12 months)."
  type        = string
  default     = "t3.micro"
}

variable "root_volume_size" {
  description = "Root EBS volume size in GiB. 8 GiB keeps the lab inside the 30 GiB Free Tier."
  type        = number
  default     = 8
}

variable "subnet_id" {
  description = "VPC Subnet ID to launch in. Empty string -> use the default VPC subnet for the AZ."
  type        = string
  default     = ""
}

variable "security_group_ids" {
  description = "Security group IDs to attach. Empty list -> the default VPC security group."
  type        = list(string)
  default     = []
}

variable "key_name" {
  description = "EC2 Key Pair name for SSH. Empty string -> no key (use SSM Session Manager)."
  type        = string
  default     = ""
}

variable "iam_instance_profile" {
  description = "IAM Instance Profile name to attach so code on the box gets temporary credentials."
  type        = string
  default     = ""
}

variable "lesson" {
  description = "Lesson slug written into the Lesson tag so a cleanup script can filter exactly these resources."
  type        = string
  default     = "0-ec2-instances-and-ami"
}
