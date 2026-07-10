# main.tf — Connect to EC2 via SSM Session Manager, terraform-first.
#
# Mental model: the MODERN way into an EC2 shell needs NO SSH key, NO open port 22,
# NO public IP or bastion. The user calls the SSM API; the SSM Agent on the instance
# already holds an outbound connection to the SSM service, so commands flow BACK to
# the agent over that channel — there is no inbound at all. Authentication + authorization
# via IAM, every session gets an audit log. Requirements: (1) SSM Agent (preinstalled on
# recent AL2023/Ubuntu AMIs), (2) an IAM instance profile carrying the managed policy
# AmazonSSMManagedInstanceCore, (3) for a private subnet without NAT: 3 Interface VPC
# Endpoints for ssm / ssmmessages / ec2messages so the agent reaches SSM without
# leaving the VPC. `terraform fmt/validate/init` run offline; `plan/apply` need AWS credentials.

locals {
  # Every resource carries this tag so the cleanup script can filter exactly this
  # lesson's resources in a shared account (avoid unwanted cost leaks).
  common_tags = {
    Course    = "devops-mastery"
    Lesson    = var.lesson
    ManagedBy = "Terraform"
  }
}

# Resolve the latest Amazon Linux 2023 AMI from SSM instead of hardcoding an AMI id
# (goes stale within weeks as AWS ships patches). AL2023 already SHIPS the SSM Agent.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ---------------------------------------------------------------------------
# Network: VPC + private subnet (NO Internet Gateway, NO public IP)
# ---------------------------------------------------------------------------

# Dedicated VPC for the lab. enable_dns_support + enable_dns_hostnames are ON so the
# interface endpoints' private DNS resolves (the agent calls ssm.<region>.amazonaws.com).
resource "aws_vpc" "lab" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, { Name = "starci-ssm-vpc" })
}

# Private subnet: NO route to an Internet Gateway, map_public_ip_on_launch = false.
# Instances launched here have no path to the Internet — this is exactly the point
# that proves Session Manager still works via interface endpoints, not the Internet.
resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.lab.id
  cidr_block              = var.private_subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = false

  tags = merge(local.common_tags, { Name = "starci-ssm-private-subnet" })
}

# ---------------------------------------------------------------------------
# Security group for the instance: NO inbound rule at all (no port 22),
# only egress so the agent can open an outbound connection to the interface endpoints.
# ---------------------------------------------------------------------------
resource "aws_security_group" "instance" {
  name        = "starci-ssm-instance-sg"
  description = "No inbound (no SSH). Egress only so the SSM Agent can reach endpoints."
  vpc_id      = aws_vpc.lab.id

  # NO ingress declared: proof there is no SSH inbound rule at all.

  # egress — lets the agent open an outbound HTTPS connection to the interface endpoints in the VPC.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all egress so the agent can dial the SSM interface endpoints."
  }

  tags = merge(local.common_tags, { Name = "starci-ssm-instance-sg" })
}

# Security group for the 3 interface endpoints: allow HTTPS (443) from inside the VPC
# to the endpoint ENIs — this is the path the agent uses to call the SSM service.
resource "aws_security_group" "endpoint" {
  name        = "starci-ssm-endpoint-sg"
  description = "Allow HTTPS from the VPC to the SSM interface endpoint ENIs."
  vpc_id      = aws_vpc.lab.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
    description = "HTTPS from inside the VPC to the endpoint network interfaces."
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "starci-ssm-endpoint-sg" })
}

# ---------------------------------------------------------------------------
# IAM: role + instance profile + attach the AmazonSSMManagedInstanceCore managed policy.
# This is the instance's "boarding pass": lets the SSM service recognize and control the agent.
# ---------------------------------------------------------------------------

# assume_role_policy — lets the service principal ec2.amazonaws.com assume this role,
# meaning an EC2 instance is allowed to "wear" the role to obtain temporary credentials.
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# The IAM role the instance will assume. No long-lived keys embedded — the instance
# fetches temporary credentials via IMDS through the profile below.
resource "aws_iam_role" "ssm" {
  name               = "starci-ssm-role-${var.lesson}"
  description        = "Role EC2 assume de SSM service dieu khien duoc agent."
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json

  tags = local.common_tags
}

# Attach the AWS-managed policy AmazonSSMManagedInstanceCore — the MINIMUM permission
# set for the SSM Agent to register, receive commands, and run Session Manager. Do NOT
# hand-write a policy here.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Instance profile wraps the role — EC2 only receives a role THROUGH an instance
# profile, never attached directly to the instance.
resource "aws_iam_instance_profile" "ssm" {
  name = "starci-ssm-profile-${var.lesson}"
  role = aws_iam_role.ssm.name

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# 3 Interface VPC Endpoints: ssm / ssmmessages / ec2messages
# Missing any one and an instance in a private subnet (no NAT) shows
# "not connected" in Session Manager — this is the failure mode in §2.1.5.
# ---------------------------------------------------------------------------

# ssm — control channel: agent registers and polls for commands (RegisterManagedInstance...).
resource "aws_vpc_endpoint" "ssm" {
  vpc_id              = aws_vpc.lab.id
  service_name        = "com.amazonaws.${var.region}.ssm"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true

  tags = merge(local.common_tags, { Name = "starci-vpce-ssm" })
}

# ssmmessages — Session Manager's data channel: the shell session's byte stream
# flows back to the agent through here. MISSING this = opening a session errors out.
resource "aws_vpc_endpoint" "ssmmessages" {
  vpc_id              = aws_vpc.lab.id
  service_name        = "com.amazonaws.${var.region}.ssmmessages"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true

  tags = merge(local.common_tags, { Name = "starci-vpce-ssmmessages" })
}

# ec2messages — the agent's channel back to the EC2 service plane (legacy but
# still required for the full Session Manager flow).
resource "aws_vpc_endpoint" "ec2messages" {
  vpc_id              = aws_vpc.lab.id
  service_name        = "com.amazonaws.${var.region}.ec2messages"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true

  tags = merge(local.common_tags, { Name = "starci-vpce-ec2messages" })
}

# ---------------------------------------------------------------------------
# (Comparison — the TRADITIONAL way) SSH key pair: created purely for COMPARISON,
# but the instance below does NOT use key_name => no SSH path at all. This is the
# proof Session Manager needs no key pair.
# ---------------------------------------------------------------------------
resource "aws_key_pair" "legacy" {
  key_name   = "starci-legacy-${var.lesson}"
  public_key = var.demo_public_key

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# EC2 instance: NO public IP, NO key_name, has an iam_instance_profile carrying
# AmazonSSMManagedInstanceCore. The ONLY way to a shell is Session Manager.
# ---------------------------------------------------------------------------
resource "aws_instance" "lab" {
  # ami — the AMI for the instance. AL2023 already ships the SSM Agent.
  ami = data.aws_ssm_parameter.al2023.value
  # instance_type — CPU/RAM shape. t3.micro is a burstable Free Tier type.
  instance_type = var.instance_type
  # subnet_id — places the instance in the private subnet (no route to the Internet).
  subnet_id = aws_subnet.private.id

  # vpc_security_group_ids — a SG with no inbound (no SSH), egress only.
  vpc_security_group_ids = [aws_security_group.instance.id]

  # associate_public_ip_address — FALSE: no public IP. This is the key point —
  # no public address at all, yet you still get a shell thanks to SSM.
  associate_public_ip_address = false

  # key_name — NOT set (left default): no SSH key pair attached. Shell access
  # goes through Session Manager, not SSH.

  # iam_instance_profile — attaches the profile carrying AmazonSSMManagedInstanceCore.
  # MISSING this and the instance will NOT show Online in SSM => Session Manager can't get in.
  iam_instance_profile = aws_iam_instance_profile.ssm.name

  # metadata_options — enforces IMDSv2 (http_tokens required) against SSRF credential theft.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # root_block_device — a gp3 root encrypted at rest, deleted on terminate (no orphans).
  root_block_device {
    volume_size           = 8
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true

    tags = merge(local.common_tags, { Name = "starci-ssm-root" })
  }

  tags = merge(local.common_tags, { Name = "starci-ssm-instance" })
}
