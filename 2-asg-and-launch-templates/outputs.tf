# outputs.tf — values printed after apply (read with `terraform output`).
output "ssm_instance_profile_name" {
  description = "Name of the IAM instance profile attached to the launch template, letting the SSM Agent register."
  value       = aws_iam_instance_profile.ssm.name
}

output "launch_template_id" {
  description = "ID of the launch template the ASG launches instances from."
  value       = aws_launch_template.lab.id
}

output "launch_template_latest_version" {
  description = "Latest version number of the launch template (bumps on every change)."
  value       = aws_launch_template.lab.latest_version
}

output "asg_name" {
  description = "Name of the Auto Scaling Group (used by aws-cli scale/refresh commands)."
  value       = aws_autoscaling_group.lab.name
}

output "asg_subnets" {
  description = "Subnet IDs the ASG spreads instances across (one per AZ in the default VPC)."
  value       = aws_autoscaling_group.lab.vpc_zone_identifier
}

output "scaling_policy_arn" {
  description = "ARN of the target-tracking policy. AWS attaches two CloudWatch alarms to it."
  value       = aws_autoscaling_policy.cpu_target.arn
}

output "lifecycle_hook_name" {
  description = "Name of the terminating lifecycle hook used for graceful drain."
  value       = aws_autoscaling_lifecycle_hook.drain.name
}
