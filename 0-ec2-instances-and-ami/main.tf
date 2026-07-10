# main.tf — EC2 instance + custom AMI lab, terraform-first.
#
# Mental model: an EC2 instance is a virtual machine carved out of a Nitro
# host. Three identity inputs decide WHAT it is (ami = the disk image,
# instance_type = the CPU/RAM shape) and WHERE it lives (subnet_id picks the
# VPC + AZ). Everything else is hardening (IMDSv2), cost control (root volume
# size/type, t-family CPU credits) and lifecycle (an AMI baked from this
# instance for reuse). `terraform fmt/validate/init` run offline; `plan/apply`
# need real AWS credentials (see .e2e/agnostic/flow-3-apply-done.md and friends).

locals {
  # Every resource carries these tags so a tag-filtered cleanup sweeps exactly
  # this lesson's resources in a shared account (no accidental cost leak).
  common_tags = {
    Course    = "devops-mastery"
    Lesson    = var.lesson
    ManagedBy = "Terraform"
  }
}

# Resolve the latest Amazon Linux 2023 AMI from SSM instead of hardcoding an
# AMI id (which goes stale every few weeks as AWS ships security patches).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# The lab EC2 instance. Each argument below maps 1:1 to a Registry argument and
# is explained line-by-line in the lesson body (codeExplaining ## 1).
resource "aws_instance" "lab" {
  # ami — AMI to use for the instance. We feed the SSM-resolved AL2023 id.
  ami = data.aws_ssm_parameter.al2023.value
  # instance_type — the CPU/RAM shape. t3.micro is a burstable Free Tier shape.
  instance_type = var.instance_type
  # availability_zone — AZ to start the instance in (must match the subnet's AZ).
  availability_zone = var.availability_zone

  # subnet_id — VPC Subnet ID to launch in. Empty string -> use the default
  # VPC's default subnet for the AZ (keeps this lesson focused on compute, not
  # networking, which lives in the AWS Foundations module).
  subnet_id = var.subnet_id != "" ? var.subnet_id : null

  # vpc_security_group_ids — list of security group IDs to associate with. Empty
  # -> the default VPC security group is used.
  vpc_security_group_ids = length(var.security_group_ids) > 0 ? var.security_group_ids : null

  # key_name — name of the EC2 Key Pair for SSH. Empty -> no key (use SSM
  # Session Manager instead of SSH, the production-preferred access path).
  key_name = var.key_name != "" ? var.key_name : null

  # iam_instance_profile — IAM Instance Profile (by name) the instance assumes,
  # so code on the box gets temporary credentials with NO long-lived keys.
  iam_instance_profile = var.iam_instance_profile != "" ? var.iam_instance_profile : null

  # user_data — cloud-init bootstrap run once at first boot. Here it installs
  # and starts nginx so the box is useful the moment it reaches `running`.
  user_data = <<-EOF
    #!/usr/bin/env bash
    set -euo pipefail
    dnf install -y nginx
    systemctl enable --now nginx
  EOF

  # associate_public_ip_address — give the instance a public IPv4 so the nginx
  # bootstrap is reachable for the lab. Production private tiers set this false.
  associate_public_ip_address = true

  # monitoring — enable CloudWatch DETAILED monitoring (1-minute metrics instead
  # of the default 5-minute). Off here to stay inside Free Tier.
  monitoring = false

  # ebs_optimized — dedicate bandwidth between the instance and EBS. Most Nitro
  # types are EBS-optimized by default; t3.micro does not need it for the lab.
  ebs_optimized = false

  # disable_api_termination — termination protection. FALSE for a lab so the
  # cleanup `terraform destroy` is not blocked. TRUE for stateful production.
  disable_api_termination = false

  # tenancy — default (shared host), dedicated, or host. Shared is cheapest and
  # correct unless a compliance rule mandates single-tenant hardware.
  tenancy = "default"

  # root_block_device — the OS disk EC2 creates from the AMI. We pin a small
  # encrypted gp3 root so the lab is near-zero cost and encrypted at rest.
  root_block_device {
    volume_size           = var.root_volume_size # GiB
    volume_type           = "gp3"                # general-purpose SSD default
    encrypted             = true                 # encrypt the root volume at rest
    delete_on_termination = true                 # do not orphan the disk on destroy
    iops                  = 3000                 # gp3 baseline (free up to 3000)
    throughput            = 125                  # gp3 baseline MiB/s (free up to 125)

    tags = merge(local.common_tags, { Name = "starci-ec2-root" })
  }

  # credit_specification — t-family CPU credit mode. `standard` (default) throttles
  # to baseline when credits run out; `unlimited` keeps full speed for a surcharge.
  # We pin `standard` so a runaway loop cannot silently rack up unlimited charges.
  credit_specification {
    cpu_credits = "standard"
  }

  # metadata_options — Instance Metadata Service (IMDS) hardening. Requiring a
  # session token (IMDSv2) blocks the SSRF credential-theft class (Capital One
  # 2019). The hop limit of 1 stops a container on the box from reaching IMDS.
  metadata_options {
    http_endpoint               = "enabled"  # IMDS reachable from the instance
    http_tokens                 = "required" # IMDSv2 only (token mandatory)
    http_put_response_hop_limit = 1          # block container/pod hops to IMDS
    instance_metadata_tags      = "enabled"  # expose instance tags via IMDS
  }

  tags = merge(local.common_tags, { Name = "starci-ec2-lab" })
}

# A custom AMI baked from the running instance. This is the "golden image"
# lifecycle: AWS snapshots the EBS root and registers a reusable AMI. The AMI
# and its backing snapshot are SEPARATE resources — destroying the AMI does not
# auto-delete the snapshot in the AWS console, but Terraform tracks and removes
# both because it owns this resource.
resource "aws_ami_from_instance" "golden" {
  name               = "starci-golden-${var.lesson}"
  source_instance_id = aws_instance.lab.id

  # snapshot_without_reboot = false (default) -> AWS stops the instance briefly
  # for a filesystem-consistent snapshot. Leave it false unless you guarantee no
  # in-flight writes, otherwise the AMI can capture a torn filesystem.
  snapshot_without_reboot = false

  tags = merge(local.common_tags, { Name = "starci-golden-ami" })

  timeouts {
    create = "15m"
  }
}
