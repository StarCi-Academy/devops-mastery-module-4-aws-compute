# variables.tf — parameterise region, lesson tag, the lab domain, and the names
# of the two existing ALBs (from the previous ELB lesson) that the weighted
# records point at. Defaults keep `validate`/`plan` runnable without overrides.
variable "region" {
  description = "AWS region the provider calls (e.g. us-east-1, ap-southeast-1)."
  type        = string
  default     = "us-east-1"
}

variable "lesson" {
  description = "Lesson slug written into the Lesson tag so a cleanup script can filter exactly these resources."
  type        = string
  default     = "4-route53-cloudfront-and-edge"
}

variable "domain" {
  description = "Apex domain of the hosted zone you OWN (e.g. lab.example.com). Records below are created under <subdomain>.<domain>."
  type        = string
  default     = "lab.example.com"
}

variable "subdomain" {
  description = "Subdomain that the weighted ALIAS records answer for (final name: <subdomain>.<domain>)."
  type        = string
  default     = "api"
}

variable "stable_alb_name" {
  description = "Name of the EXISTING stable (v1) ALB created in the ELB lesson. Looked up via the aws_lb data source."
  type        = string
  default     = "starci-alb-stable"
}

variable "canary_alb_name" {
  description = "Name of the EXISTING canary (v2) ALB. The 20% weighted record points here."
  type        = string
  default     = "starci-alb-canary"
}

variable "canary_health_path" {
  description = "Path the canary health check probes. Override to a 404 path (e.g. /does-not-exist) to simulate an unhealthy canary and observe Route 53 fail-away."
  type        = string
  default     = "/healthz"
}
