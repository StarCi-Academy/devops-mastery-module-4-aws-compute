# main.tf — ELB family for EC2: an L7 ALB with path-based routing + an L4 NLB
# that preserves the client IP.
#
# Mental model: a load balancer is a managed reverse proxy. The ALB is L7 — it
# parses HTTP and routes by path/host/header, terminating TLS. The NLB is L4 —
# it forwards raw TCP/UDP with extreme throughput and can hand the backend the
# real client IP. A TARGET GROUP is a reusable bucket of backends plus a health
# check; a LISTENER is the port the LB listens on; a LISTENER RULE is an
# if-condition-then-action on top of a listener (ALB only).

locals {
  # Every resource carries these tags so a tag-filtered cleanup sweeps exactly
  # this lesson's resources in a shared account (no accidental cost leak).
  common_tags = {
    Course    = "devops-mastery"
    Lesson    = var.lesson
    ManagedBy = "Terraform"
  }
}

# --- Networking lookups: reuse the account default VPC + its public subnets ---
# Discovering the VPC/subnets means the lab runs without depending on a prior
# networking lesson. An ALB needs >= 2 subnets in DIFFERENT AZs for HA.
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  # us-east-1e does not support t3.micro; exclude it so subnet index [1] is safe.
  filter {
    name   = "availabilityZone"
    values = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"]
  }
}

# Latest Amazon Linux 2023 AMI from SSM (no stale hardcoded AMI id).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# --- Security groups ---
# ALB SG: allow HTTP :80 from the internet, all egress to the targets. NLB has
# NO security group of its own (see aws_lb.net) — security for NLB targets is
# enforced on the INSTANCE SG below, against the real client IP.
resource "aws_security_group" "alb" {
  name        = "starci-alb-sg"
  description = "ALB public HTTP :80"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "HTTP from anywhere"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "starci-alb-sg" })
}

# Instance SG. Because the NLB preserves the client IP (preserve_client_ip), the
# backend sees the REAL client source IP, NOT the NLB's. So the TCP :5432 rule
# must allow the client CIDR (here 0.0.0.0/0 for the lab), and :80 is opened to
# the ALB SG only. This is the single most common NLB gotcha.
resource "aws_security_group" "backend" {
  name        = "starci-backend-sg"
  description = "Backend targets: HTTP from ALB, TCP 5432 from preserved client IPs"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description     = "HTTP :80 from the ALB security group"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  ingress {
    description = "TCP :5432 from preserved client IPs (NLB has no SG of its own)"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "starci-backend-sg" })
}

# --- Backend EC2 instances ---
# Two tiny nginx boxes serving distinct text so path routing is observable: the
# "api" box answers /api/health, the "web" box answers /. user_data installs
# nginx via cloud-init. IMDSv2 is forced to block the SSRF metadata-theft class.
# The "api" box ALSO runs a minimal TCP listener on :5432 (socat) so the NLB
# TCP target group (aws_lb_target_group.tcp) has something to health-check and
# forward to -- it stands in for a real TCP service (e.g. a DB proxy).
resource "aws_instance" "api" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = data.aws_subnets.default.ids[0]
  vpc_security_group_ids = [aws_security_group.backend.id]

  metadata_options {
    http_tokens = "required"
  }

  user_data = <<-EOF
    #!/bin/bash
    dnf install -y nginx socat
    mkdir -p /usr/share/nginx/html/api
    echo 'served by api' > /usr/share/nginx/html/index.html
    echo '{"status":"healthy","tier":"api"}' > /usr/share/nginx/html/api/health
    systemctl enable --now nginx

    cat <<'UNIT' > /etc/systemd/system/tcp-5432.service
    [Unit]
    Description=Minimal TCP listener on :5432 (stands in for a DB proxy) for the NLB preserve_client_ip lab
    After=network.target

    [Service]
    ExecStart=/usr/bin/socat TCP-LISTEN:5432,fork,reuseaddr SYSTEM:/bin/cat
    Restart=always

    [Install]
    WantedBy=multi-user.target
    UNIT
    systemctl daemon-reload
    systemctl enable --now tcp-5432
  EOF

  tags = merge(local.common_tags, { Name = "starci-api" })
}

resource "aws_instance" "web" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = data.aws_subnets.default.ids[1]
  vpc_security_group_ids = [aws_security_group.backend.id]

  metadata_options {
    http_tokens = "required"
  }

  user_data = <<-EOF
    #!/bin/bash
    dnf install -y nginx
    echo 'served by web' > /usr/share/nginx/html/index.html
    systemctl enable --now nginx
  EOF

  tags = merge(local.common_tags, { Name = "starci-web" })
}

# --- ALB (L7) ---
# load_balancer_type=application + internet-facing (internal=false). Two HA
# subnets in different AZs. Several production-grade attributes are set
# explicitly rather than left at provider defaults so intent is visible.
resource "aws_lb" "app" {
  name               = "starci-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = slice(data.aws_subnets.default.ids, 0, 2)

  idle_timeout               = 60    # ALB-only: drop idle keep-alive after 60s
  enable_deletion_protection = false # MUST be false so `terraform destroy` works in the lab
  drop_invalid_header_fields = true  # ALB-only: defends against HTTP request smuggling
  preserve_host_header       = true  # forward the client's original Host (needed for vhost routing)
  xff_header_processing_mode = "append"

  tags = merge(local.common_tags, { Name = "starci-alb" })
}

# tg-web: the DEFAULT target group. health_check.path = "/" is fine here because
# the web box serves 200 at "/". round_robin is explicit (LOR is the better
# default for uneven latency, shown as a comment for contrast).
resource "aws_lb_target_group" "web" {
  name        = "starci-tg-web"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = data.aws_vpc.default.id
  target_type = "instance"

  deregistration_delay          = 30 # default 300s is too long for fast deploys
  load_balancing_algorithm_type = "round_robin"

  health_check {
    enabled             = true
    protocol            = "HTTP"
    path                = "/"
    port                = "traffic-port"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 15
    timeout             = 5
    matcher             = "200"
  }

  # Declared but OFF: a stateful app would flip this on; modern stateless apps
  # keep it off and store sessions in Redis.
  stickiness {
    type            = "lb_cookie"
    cookie_duration = 3600
    enabled         = false
  }

  tags = merge(local.common_tags, { Name = "starci-tg-web" })
}

# tg-api: the path-routed target group. health_check.path MUST be /api/health,
# not "/", because the api box returns 404 on "/" -> would be marked unhealthy.
resource "aws_lb_target_group" "api" {
  name        = "starci-tg-api"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = data.aws_vpc.default.id
  target_type = "instance"

  deregistration_delay = 30

  health_check {
    enabled             = true
    protocol            = "HTTP"
    path                = "/api/health"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 15
    timeout             = 5
    matcher             = "200"
  }

  tags = merge(local.common_tags, { Name = "starci-tg-api" })
}

# Register the instances into their target groups. For target_type=instance,
# target_id is the EC2 instance id.
resource "aws_lb_target_group_attachment" "web" {
  target_group_arn = aws_lb_target_group.web.arn
  target_id        = aws_instance.web.id
  port             = 80
}

resource "aws_lb_target_group_attachment" "api" {
  target_group_arn = aws_lb_target_group.api.arn
  target_id        = aws_instance.api.id
  port             = 80
}

# HTTP :80 listener. default_action forwards to tg-web when no rule matches.
# (Production HTTPS pattern: change this to a redirect action -> :443, and add a
# second HTTPS listener with certificate_arn + ssl_policy. That needs ACM, which
# is out of scope here.)
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }

  tags = merge(local.common_tags, { Name = "starci-http-listener" })
}

# Rule: IF path is /api/* THEN forward to tg-api. priority 100 leaves room to
# insert rules before/after (10, 100, 200 spacing idiom). The `forward` block
# form (vs the scalar target_group_arn) is what enables WEIGHTED canary splits.
resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 100

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }

  action {
    type = "forward"
    forward {
      target_group {
        arn    = aws_lb_target_group.api.arn
        weight = 100 # set e.g. 90 here + a second target_group weight=10 for a canary
      }
      stickiness {
        enabled  = false
        duration = 3600
      }
    }
  }
}

# --- NLB (L4) ---
# load_balancer_type=network. NLB has NO security_groups argument here: we bind a
# STATIC Elastic IP per subnet via subnet_mapping so the public IP never changes
# (firewall whitelisting / DNS not depending on AWS-managed names).
resource "aws_eip" "nlb" {
  domain = "vpc"
  tags   = merge(local.common_tags, { Name = "starci-nlb-eip" })
}

resource "aws_lb" "net" {
  name               = "starci-nlb"
  internal           = false
  load_balancer_type = "network"

  # cross-zone is OFF by default on NLB (cross-AZ data is billed); turn ON only
  # if you need even spread across AZs and accept the data charge.
  enable_cross_zone_load_balancing = true

  subnet_mapping {
    subnet_id     = data.aws_subnets.default.ids[0]
    allocation_id = aws_eip.nlb.id
  }

  tags = merge(local.common_tags, { Name = "starci-nlb" })
}

# TCP target group on :5432. preserve_client_ip=true hands the backend the real
# client IP (audit/geo/rate-limit). connection_termination resets the TCP
# connection when a target deregisters instead of lingering.
resource "aws_lb_target_group" "tcp" {
  name        = "starci-tg-tcp"
  port        = 5432
  protocol    = "TCP"
  vpc_id      = data.aws_vpc.default.id
  target_type = "instance"

  preserve_client_ip     = true
  connection_termination = true
  deregistration_delay   = 30

  health_check {
    enabled             = true
    protocol            = "TCP"
    healthy_threshold   = 3
    unhealthy_threshold = 3
    interval            = 30
  }

  tags = merge(local.common_tags, { Name = "starci-tg-tcp" })
}

resource "aws_lb_target_group_attachment" "tcp" {
  target_group_arn = aws_lb_target_group.tcp.arn
  target_id        = aws_instance.api.id
  port             = 5432
}

# TCP :5432 listener on the NLB. No rules on NLB listeners (L4 has no path/host),
# just a default forward to the TCP target group.
resource "aws_lb_listener" "tcp" {
  load_balancer_arn = aws_lb.net.arn
  port              = 5432
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tcp.arn
  }

  tags = merge(local.common_tags, { Name = "starci-tcp-listener" })
}
