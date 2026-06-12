# outputs.tf — values printed after apply (read with `terraform output`).
output "instance_id" {
  description = "ID of the lab EC2 instance."
  value       = aws_instance.lab.id
}

output "public_ip" {
  description = "Public IPv4 of the lab instance (reach the nginx bootstrap here)."
  value       = aws_instance.lab.public_ip
}

output "root_volume_id" {
  description = "ID of the encrypted gp3 root volume created from the AMI."
  value       = aws_instance.lab.root_block_device[0].volume_id
}

output "golden_ami_id" {
  description = "ID of the custom AMI baked from the lab instance."
  value       = aws_ami_from_instance.golden.id
}
