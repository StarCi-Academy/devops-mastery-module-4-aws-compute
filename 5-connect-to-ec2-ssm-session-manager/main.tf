# main.tf — Connect to EC2 qua SSM Session Manager, terraform-first.
#
# Mental model: cach HIEN DAI vao shell EC2 KHONG can SSH key, KHONG mo port 22,
# KHONG can public IP hay bastion. User goi SSM API; SSM Agent tren instance da
# mo ket noi outbound san toi SSM service, nen lenh di NGUOC ve agent qua kenh
# do — khong he co inbound nao. Xac thuc + phan quyen bang IAM, moi phien co
# audit log. Dieu kien: (1) SSM Agent (co san tren AMI AL2023/Ubuntu moi),
# (2) IAM instance profile gan managed policy AmazonSSMManagedInstanceCore,
# (3) voi private subnet khong NAT: 3 Interface VPC Endpoint cho ssm /
# ssmmessages / ec2messages de agent toi duoc SSM ma khong ra Internet.
# `terraform fmt/validate/init` chay offline; `plan/apply` can AWS credentials.

locals {
  # Moi resource mang tag nay de cleanup loc dung resource cua lesson trong
  # shared account (khong ro ri cost ngoai y muon).
  common_tags = {
    Course    = "devops-mastery"
    Lesson    = var.lesson
    ManagedBy = "Terraform"
  }
}

# Resolve AMI Amazon Linux 2023 moi nhat tu SSM thay vi hardcode AMI id (stale
# sau vai tuan khi AWS day patch). AL2023 da co SAN SSM Agent.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ---------------------------------------------------------------------------
# Mang: VPC + private subnet (KHONG co Internet Gateway, KHONG public IP)
# ---------------------------------------------------------------------------

# VPC rieng cho lab. enable_dns_support + enable_dns_hostnames BAT de private
# DNS cua interface endpoint resolve duoc (agent goi ten ssm.<region>.amazonaws.com).
resource "aws_vpc" "lab" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, { Name = "starci-ssm-vpc" })
}

# Private subnet: KHONG gan route ra Internet Gateway, map_public_ip_on_launch
# = false. Instance trong day khong co duong ra Internet — chinh la diem chung
# minh Session Manager van vao duoc nho interface endpoint chu khong qua Internet.
resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.lab.id
  cidr_block              = var.private_subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = false

  tags = merge(local.common_tags, { Name = "starci-ssm-private-subnet" })
}

# ---------------------------------------------------------------------------
# Security group cho instance: KHONG co inbound rule nao (khong port 22),
# chi cho egress de agent mo ket noi outbound toi interface endpoint.
# ---------------------------------------------------------------------------
resource "aws_security_group" "instance" {
  name        = "starci-ssm-instance-sg"
  description = "No inbound (no SSH). Egress only so the SSM Agent can reach endpoints."
  vpc_id      = aws_vpc.lab.id

  # KHONG khai bao ingress: chung minh khong he co SSH inbound rule.

  # egress — cho agent mo ket noi outbound HTTPS toi interface endpoint trong VPC.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all egress so the agent can dial the SSM interface endpoints."
  }

  tags = merge(local.common_tags, { Name = "starci-ssm-instance-sg" })
}

# Security group cho 3 interface endpoint: cho HTTPS (443) tu trong VPC vao ENI
# cua endpoint — day la duong agent goi toi SSM service.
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
# IAM: role + instance profile + attach managed policy AmazonSSMManagedInstanceCore
# Day la "ve thong hanh" cho instance: cho SSM service nhan dien + dieu khien agent.
# ---------------------------------------------------------------------------

# assume_role_policy — cho service principal ec2.amazonaws.com assume role nay,
# tuc instance EC2 duoc phep "deo" role de lay temporary credential.
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# IAM role instance se assume. Khong nhung key dai han — instance lay temporary
# credential qua IMDS nho profile ben duoi.
resource "aws_iam_role" "ssm" {
  name               = "starci-ssm-role-${var.lesson}"
  description        = "Role EC2 assume de SSM service dieu khien duoc agent."
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json

  tags = local.common_tags
}

# Gan managed policy AWS-quan-ly AmazonSSMManagedInstanceCore — bo quyen TOI THIEU
# de SSM Agent dang ky, nhan lenh va chay Session Manager. KHONG tu viet policy.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Instance profile boc role — EC2 chi nhan duoc role THONG QUA instance profile,
# khong gan role truc tiep vao instance.
resource "aws_iam_instance_profile" "ssm" {
  name = "starci-ssm-profile-${var.lesson}"
  role = aws_iam_role.ssm.name

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# 3 Interface VPC Endpoint: ssm / ssmmessages / ec2messages
# Thieu bat ky cai nao thi instance trong private subnet (khong NAT) se hien
# "not connected" trong Session Manager — day la failure mode o §2.1.5.
# ---------------------------------------------------------------------------

# ssm — control channel: agent dang ky va poll lenh (RegisterManagedInstance...).
resource "aws_vpc_endpoint" "ssm" {
  vpc_id              = aws_vpc.lab.id
  service_name        = "com.amazonaws.${var.region}.ssm"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true

  tags = merge(local.common_tags, { Name = "starci-vpce-ssm" })
}

# ssmmessages — data channel cua Session Manager: stream byte cua phien shell
# di nguoc ve agent qua day. THIEU cai nay = mo session bao loi.
resource "aws_vpc_endpoint" "ssmmessages" {
  vpc_id              = aws_vpc.lab.id
  service_name        = "com.amazonaws.${var.region}.ssmmessages"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true

  tags = merge(local.common_tags, { Name = "starci-vpce-ssmmessages" })
}

# ec2messages — kenh agent goi ve EC2 service plane (legacy nhung van can cho
# luong Session Manager day du).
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
# (Doi chung — cach TRUYEN THONG) Key pair SSH: tao san de SO SANH, nhung
# instance ben duoi KHONG dung key_name => khong co duong SSH. Day la bang chung
# Session Manager khong can key pair.
# ---------------------------------------------------------------------------
resource "aws_key_pair" "legacy" {
  key_name   = "starci-legacy-${var.lesson}"
  public_key = var.demo_public_key

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# EC2 instance: KHONG public IP, KHONG key_name, co iam_instance_profile gan
# AmazonSSMManagedInstanceCore. Vao shell DUY NHAT qua Session Manager.
# ---------------------------------------------------------------------------
resource "aws_instance" "lab" {
  # ami — AMI dung cho instance. AL2023 da co san SSM Agent.
  ami = data.aws_ssm_parameter.al2023.value
  # instance_type — hinh dang CPU/RAM. t3.micro la burstable Free Tier.
  instance_type = var.instance_type
  # subnet_id — dat instance vao private subnet (khong co route ra Internet).
  subnet_id = aws_subnet.private.id

  # vpc_security_group_ids — SG khong co inbound (khong SSH), chi egress.
  vpc_security_group_ids = [aws_security_group.instance.id]

  # associate_public_ip_address — FALSE: khong public IP. Day la diem cot loi —
  # khong co dia chi cong khai van vao shell duoc nho SSM.
  associate_public_ip_address = false

  # key_name — KHONG dat (de mac dinh): khong gan SSH key pair nao. Vao shell
  # qua Session Manager, khong qua SSH.

  # iam_instance_profile — gan profile co AmazonSSMManagedInstanceCore. THIEU cai
  # nay thi instance KHONG hien Online trong SSM => Session Manager khong vao duoc.
  iam_instance_profile = aws_iam_instance_profile.ssm.name

  # metadata_options — ep IMDSv2 (http_tokens required) chong SSRF danh cap credential.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # root_block_device — root gp3 ma hoa at-rest, xoa khi terminate (khong mo coi).
  root_block_device {
    volume_size           = 8
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true

    tags = merge(local.common_tags, { Name = "starci-ssm-root" })
  }

  tags = merge(local.common_tags, { Name = "starci-ssm-instance" })
}
