# outputs.tf — values printed after apply (read with `terraform output`).
output "alb_dns_name" {
  description = "Public DNS of the ALB. curl http://<this>/ -> tg-web, curl http://<this>/api/health -> tg-api."
  value       = aws_lb.app.dns_name
}

output "nlb_dns_name" {
  description = "Public DNS of the NLB. TCP :5432 forwards to tg-tcp with the client IP preserved."
  value       = aws_lb.net.dns_name
}

output "tg_api_arn" {
  description = "ARN of the /api/* target group (the listener rule forwards here)."
  value       = aws_lb_target_group.api.arn
}

output "tg_web_arn" {
  description = "ARN of the default /web target group (the listener default_action forwards here)."
  value       = aws_lb_target_group.web.arn
}

output "tg_tcp_arn" {
  description = "ARN of the NLB TCP target group with preserve_client_ip enabled."
  value       = aws_lb_target_group.tcp.arn
}

output "nlb_eip_allocation" {
  description = "Allocation ID of the static Elastic IP bound to the NLB via subnet_mapping (firewall whitelisting)."
  value       = aws_eip.nlb.allocation_id
}
