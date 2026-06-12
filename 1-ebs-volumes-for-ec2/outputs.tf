# outputs.tf — values printed after apply (read with `terraform output`).
output "instance_id" {
  description = "EC2 instance the gp3 volume is attached to."
  value       = aws_instance.lab.id
}

output "gp3_volume_id" {
  description = "ID of the gp3 data volume (the one snapshotted and attached)."
  value       = aws_ebs_volume.gp3.id
}

output "io2_volume_arn" {
  description = "ARN of the io2 provisioned-IOPS volume."
  value       = aws_ebs_volume.io2.arn
}

output "snapshot_id" {
  description = "ID of the point-in-time snapshot taken from the gp3 volume."
  value       = aws_ebs_snapshot.gp3.id
}

output "default_encryption_enabled" {
  description = "Whether account+region default EBS encryption is now ON."
  value       = aws_ebs_encryption_by_default.this.enabled
}
