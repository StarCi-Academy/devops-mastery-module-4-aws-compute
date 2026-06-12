# variables.tf — parameterise region, instance type, capacity bounds and lesson tag.
variable "region" {
  description = "AWS region the provider calls (e.g. us-east-1, ap-southeast-1)."
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type the ASG launches. t3.micro is Free Tier eligible (750h/month total across ALL instances in the first 12 months)."
  type        = string
  default     = "t3.micro"
}

variable "min_size" {
  description = "Minimum ASG capacity. The ASG never scales below this even under zero load."
  type        = number
  default     = 1
}

variable "max_size" {
  description = "Maximum ASG capacity. The scaling policy can never launch more than this — the hard cost ceiling for the lab."
  type        = number
  default     = 3
}

variable "desired_capacity" {
  description = "Initial target instance count. NOTE: once a scaling policy is attached, AWS overwrites this at runtime, so the ASG ignores changes to it (see lifecycle.ignore_changes in main.tf)."
  type        = number
  default     = 2
}

variable "cpu_target_value" {
  description = "Average CPU % the target-tracking policy holds the fleet at. AWS auto-derives the scale-out/scale-in step from this single number."
  type        = number
  default     = 70
}

variable "lesson" {
  description = "Lesson slug written into the Lesson tag so a cleanup script can filter exactly these resources in a shared account."
  type        = string
  default     = "2-asg-and-launch-templates"
}
