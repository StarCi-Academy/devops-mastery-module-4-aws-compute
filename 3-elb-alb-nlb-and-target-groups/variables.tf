# variables.tf — parameterise region, lesson tag and instance type. The VPC and
# subnets are discovered from the account's default VPC (see main.tf data
# sources) so the lab needs no prior networking lesson to run.
variable "region" {
  description = "AWS region the provider calls (e.g. us-east-1, ap-southeast-1)."
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type for the backend web/api targets. t3.micro is Free Tier eligible (750h/month in the first 12 months)."
  type        = string
  default     = "t3.micro"
}

variable "lesson" {
  description = "Lesson slug written into the Lesson tag so a cleanup script can filter exactly these resources."
  type        = string
  default     = "3-elb-alb-nlb-and-target-groups"
}
