# outputs.tf — gia tri in sau apply (doc bang `terraform output`).
output "instance_id" {
  description = "ID cua instance lab — dung lam target cho `aws ssm start-session`."
  value       = aws_instance.lab.id
}

output "instance_profile_name" {
  description = "Ten instance profile gan AmazonSSMManagedInstanceCore."
  value       = aws_iam_instance_profile.ssm.name
}

output "private_subnet_id" {
  description = "ID cua private subnet (khong co route ra Internet)."
  value       = aws_subnet.private.id
}

output "ssm_endpoint_ids" {
  description = "ID cua 3 interface endpoint ssm / ssmmessages / ec2messages."
  value = [
    aws_vpc_endpoint.ssm.id,
    aws_vpc_endpoint.ssmmessages.id,
    aws_vpc_endpoint.ec2messages.id,
  ]
}
