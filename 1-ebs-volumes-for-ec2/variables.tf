# variables.tf — parameterise region, lesson tag, AZ and instance type.
variable "region" {
  description = "AWS region the provider calls (e.g. us-east-1, ap-southeast-1)."
  type        = string
  default     = "us-east-1"
}

variable "availability_zone" {
  description = "AZ for the EC2 instance AND its EBS volumes. EBS is AZ-scoped: a volume can only attach to an instance in the SAME AZ."
  type        = string
  default     = "us-east-1a"
}

variable "instance_type" {
  description = "EC2 instance type. t3.micro is Free Tier eligible (750h/month in the first 12 months)."
  type        = string
  default     = "t3.micro"
}

variable "lesson" {
  description = "Lesson slug written into the Lesson tag so a cleanup script can filter exactly these resources."
  type        = string
  default     = "1-ebs-volumes-for-ec2"
}
