# main.tf — EBS block storage for EC2: gp3 vs io2 vs st1, attach/detach,
# snapshot, and account-wide default encryption.
#
# Mental model: an EBS volume is a network-attached virtual disk that lives in
# ONE Availability Zone. An EC2 instance in the same AZ attaches it as a block
# device (/dev/sdf -> /dev/nvme1n1 inside the guest). Volume TYPE decides the
# performance/price curve (gp3 general SSD, io2 provisioned-IOPS SSD, st1
# throughput HDD). A snapshot is a point-in-time, incremental copy in S3.

locals {
  # Every resource carries these tags so a tag-filtered cleanup sweeps exactly
  # this lesson's resources in a shared account (no accidental cost leak).
  common_tags = {
    Course    = "devops-mastery"
    Lesson    = var.lesson
    ManagedBy = "Terraform"
  }
}

# Account + region wide switch: every NEWLY created EBS volume (and snapshot
# copy) is encrypted at rest with the default aws/ebs KMS key. It does NOT
# touch volumes that already exist, and removing this resource turns the
# setting OFF again. This is the cheapest baseline security control for EBS.
resource "aws_ebs_encryption_by_default" "this" {
  enabled = true
}

# Resolve the latest Amazon Linux 2023 AMI from SSM instead of hardcoding an
# AMI id (which goes stale every few weeks as AWS ships security patches).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# A minimal EC2 instance to attach a volume to. The root volume is created by
# EC2 itself; the data volumes below are separate aws_ebs_volume resources so
# we can demonstrate each type and the attach/detach lifecycle explicitly.
resource "aws_instance" "lab" {
  ami               = data.aws_ssm_parameter.al2023.value
  instance_type     = var.instance_type
  availability_zone = var.availability_zone

  # IMDSv2-only (token required) blocks the SSRF class of metadata theft.
  metadata_options {
    http_tokens = "required"
  }

  tags = merge(local.common_tags, { Name = "starci-ebs-lab" })
}

# gp3 — the general-purpose SSD DEFAULT for ~80% of workloads. Unlike gp2,
# gp3 decouples IOPS/throughput from size: a 10 GiB gp3 still gets the 3000
# IOPS + 125 MiB/s baseline for FREE. You only pay extra when you provision
# ABOVE baseline (here we stay at baseline to keep the lab near-zero cost).
resource "aws_ebs_volume" "gp3" {
  availability_zone = var.availability_zone
  size              = 10
  type              = "gp3"
  iops              = 3000 # baseline; gp3 supports 3000-16000
  throughput        = 125  # MiB/s baseline; gp3-only argument

  tags = merge(local.common_tags, { Name = "starci-ebs-gp3" })
}

# io2 — provisioned-IOPS SSD for latency-sensitive OLTP databases. IOPS is
# PROVISIONED independently of size (you pay per IOPS-month), so 4000 IOPS on
# a 4 GiB volume is valid. io2 is also the only family (with io1) that can set
# multi_attach_enabled to share one volume across instances with a cluster FS.
resource "aws_ebs_volume" "io2" {
  availability_zone = var.availability_zone
  size              = 4
  type              = "io2"
  iops              = 4000 # provisioned, billed per IOPS-month

  tags = merge(local.common_tags, { Name = "starci-ebs-io2" })
}

# st1 — throughput-optimised HDD for large, sequential, cold workloads (log
# processing, big-data scans). High MiB/s but LOW IOPS, so it is wrong for
# random small I/O. st1 has a 125 GiB minimum size and does NOT take an iops
# argument (HDD types are throughput-, not IOPS-, provisioned).
resource "aws_ebs_volume" "st1" {
  availability_zone = var.availability_zone
  size              = 125
  type              = "st1"

  tags = merge(local.common_tags, { Name = "starci-ebs-st1" })
}

# Attach the gp3 data volume to the instance as /dev/sdf. The attachment is its
# OWN resource: Terraform builds an implicit edge to both the volume and the
# instance, and detaches on destroy. device_name is the logical name AWS maps
# to /dev/nvme1n1 inside a Nitro guest — never hardcode the in-guest name.
resource "aws_volume_attachment" "gp3" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.gp3.id
  instance_id = aws_instance.lab.id

  # Stop the instance before detaching so the guest unmounts cleanly instead of
  # ripping the disk away under a live filesystem (avoids corruption).
  stop_instance_before_detaching = true
}

# A point-in-time snapshot of the gp3 volume. Snapshots are INCREMENTAL: the
# first one is a full copy to S3, later ones store only changed blocks. It
# inherits encryption from the source volume. We give it a generous timeout
# because the create blocks until the copy to S3 reports completed.
resource "aws_ebs_snapshot" "gp3" {
  volume_id   = aws_ebs_volume.gp3.id
  description = "Point-in-time snapshot of the gp3 data volume (lesson 1)."

  tags = merge(local.common_tags, { Name = "starci-ebs-gp3-snap" })

  timeouts {
    create = "15m"
  }
}
