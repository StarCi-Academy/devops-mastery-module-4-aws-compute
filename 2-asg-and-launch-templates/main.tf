# main.tf — Auto Scaling Group + Launch Template: a versioned config snapshot,
# an ASG spread multi-AZ, target-tracking auto-scaling, a graceful-drain
# lifecycle hook, and a rolling instance-refresh config.
#
# Mental model: a LAUNCH TEMPLATE is an immutable, versioned blueprint (AMI,
# type, security, user-data, IMDSv2). An AUTO SCALING GROUP launches N copies of
# that blueprint, keeps the count between min/max, spreads them across AZs, and
# self-heals failed instances. A SCALING POLICY moves the count toward a metric
# target. A LIFECYCLE HOOK pauses an instance mid-launch/mid-terminate so a
# custom drain/bootstrap script can run before AWS proceeds.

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

# The default VPC and its subnets give the ASG somewhere to place instances.
# Passing every default subnet to vpc_zone_identifier is what makes the ASG
# spread across multiple Availability Zones.
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# ---------------------------------------------------------------------------
# IAM role + instance profile — lets the SSM Agent baked into Amazon Linux
# 2023 authenticate to Systems Manager (Session Manager, Run Command) without
# embedding any credential on the instance. Without this, every EC2 instance
# the ASG launches boots WITHOUT an IAM role, the SSM Agent never registers,
# and `aws ssm send-command` fails with InvalidInstanceId for any instance.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ssm" {
  name               = "starci-asg-ssm-${var.lesson}"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  name = "starci-asg-ssm-${var.lesson}"
  role = aws_iam_role.ssm.name
}

# ---------------------------------------------------------------------------
# Launch Template — the immutable, versioned blueprint the ASG launches from.
# ---------------------------------------------------------------------------
resource "aws_launch_template" "lab" {
  # name_prefix (not name) lets Terraform create a NEW template before destroying
  # the old one on replace, so there is never a name collision (create-before-destroy).
  name_prefix = "starci-asg-lt-"

  image_id      = data.aws_ssm_parameter.al2023.value
  instance_type = var.instance_type

  # user_data MUST be base64-encoded here — the EC2 API stores it as base64 and
  # the launch template argument expects the already-encoded string.
  user_data = base64encode(file("${path.module}/user-data.sh"))

  # IMDSv2-only: http_tokens = "required" forces token-based metadata access,
  # blocking the SSRF metadata-theft class (the Capital One 2019 breach pattern).
  # hop_limit 1 keeps the token from leaking out through a container network hop.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # Attaches the SSM instance profile so the SSM Agent can register and accept
  # Run Command / Session Manager without any credential baked into user-data.
  iam_instance_profile {
    name = aws_iam_instance_profile.ssm.name
  }

  # "unlimited" lets a T3 burst past its baseline indefinitely (small surcharge
  # only if sustained). Without this, "standard" mode throttles the instance
  # back to baseline the moment its CPU credit balance hits zero — which the
  # user-data boot script itself already does (installing nginx + stress-ng is
  # CPU-heavy), so a "standard" instance can never sustain the CPU the target-
  # tracking policy needs to see for a real scale-out.
  credit_specification {
    cpu_credits = "unlimited"
  }

  # Free 5-minute basic monitoring is enough for the lab; detailed (1-min)
  # monitoring is billed per instance, so we leave it off.
  monitoring {
    enabled = false
  }

  # Tag the INSTANCES the template launches (resource_type = "instance"); without
  # this the EC2 instances would be untagged even though the template is tagged.
  tag_specifications {
    resource_type = "instance"
    tags          = merge(local.common_tags, { Name = "starci-asg-instance" })
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Auto Scaling Group — keeps capacity between min/max, spreads multi-AZ.
# ---------------------------------------------------------------------------
resource "aws_autoscaling_group" "lab" {
  name = "starci-asg-${var.lesson}"

  # min/max are REQUIRED and bound the fleet. desired is the initial target.
  min_size         = var.min_size
  max_size         = var.max_size
  desired_capacity = var.desired_capacity

  # Multiple subnets across AZs → the ASG balances instances across those AZs and
  # relaunches in a surviving AZ if one goes down (self-healing).
  vpc_zone_identifier = data.aws_subnets.default.ids

  # Follow $Latest so a new template version rolls out via instance refresh.
  # Production often pins a number instead for deterministic rollback.
  launch_template {
    id      = aws_launch_template.lab.id
    version = "$Latest"
  }

  # EC2 check only verifies the hypervisor sees the instance; switch to "ELB"
  # in production to fail instances whose APP is down (via target-group health).
  health_check_type         = "EC2"
  health_check_grace_period = 120

  # OldestInstance first means a scale-in / refresh retires the longest-running
  # (and oldest-template) instance first — the safe default for rolling forward.
  termination_policies = ["OldestInstance"]

  # Rolling replace when the template changes: keep >= 90% of desired healthy at
  # all times and give each new instance 120s to warm up before counting it.
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 90
      instance_warmup        = 120
    }
    # Any change to these properties (not just the LT) also triggers a refresh.
    triggers = ["tag"]
  }

  dynamic "tag" {
    for_each = local.common_tags
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  # A target-tracking policy OVERWRITES desired_capacity at runtime; without this
  # ignore, every `terraform apply` would fight the autoscaler and reset the count.
  lifecycle {
    ignore_changes = [desired_capacity]
  }
}

# ---------------------------------------------------------------------------
# Target-tracking scaling policy — hold average CPU at the target value.
# AWS auto-creates TWO CloudWatch alarms (AlarmHigh + AlarmLow) behind this.
# ---------------------------------------------------------------------------
resource "aws_autoscaling_policy" "cpu_target" {
  name                   = "cpu-target-${var.cpu_target_value}"
  autoscaling_group_name = aws_autoscaling_group.lab.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.cpu_target_value
  }
}

# ---------------------------------------------------------------------------
# Terminating lifecycle hook — pause each instance at Terminating:Wait so a
# drain script can deregister from the load balancer and finish in-flight work.
# default_result = CONTINUE means: if the heartbeat times out, proceed with the
# terminate anyway (vs ABANDON, which force-terminates and skips the rest).
# ---------------------------------------------------------------------------
resource "aws_autoscaling_lifecycle_hook" "drain" {
  name                   = "drain-before-terminate"
  autoscaling_group_name = aws_autoscaling_group.lab.name
  lifecycle_transition   = "autoscaling:EC2_INSTANCE_TERMINATING"
  heartbeat_timeout      = 120
  default_result         = "CONTINUE"
}
