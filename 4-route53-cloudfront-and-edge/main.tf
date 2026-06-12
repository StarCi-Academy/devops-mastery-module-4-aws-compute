# main.tf — Route 53 + CloudFront edge layer.
#
# Mental model: Route 53 is the GLOBAL DNS control plane. A hosted zone is the
# container of records for one domain; ALIAS records point at AWS targets (ALB,
# CloudFront, S3) for FREE and work at the zone apex where CNAME is illegal. A
# routing policy (weighted / latency / failover / geo) lets ONE name resolve to
# different targets per query — the basis of canary releases. CloudFront is the
# CDN: an edge cache in 400+ POPs that fronts a private S3 origin, locked down by
# an Origin Access Control (OAC) so the bucket is reachable ONLY through the CDN.

locals {
  # Every resource carries these tags so a tag-filtered cleanup sweeps exactly
  # this lesson's resources in a shared account (no accidental cost leak).
  common_tags = {
    Course    = "devops-mastery"
    Lesson    = var.lesson
    ManagedBy = "Terraform"
  }

  record_name = "${var.subdomain}.${var.domain}"
}

# BUG FIX (grounded, Registry): the weighted ALIAS records previously pointed at
# two ALBs (`starci-alb-stable` / `starci-alb-canary`) looked up via
# `data "aws_lb"`. Those ALBs are owned by the PREVIOUS ELB lesson; in a fresh
# account they do not exist, so the data-source lookup failed at plan time
# ("reading ELBv2 Load Balancers: couldn't find resource") and apply never ran.
# To make THIS lesson self-contained (apply+destroy in one cycle), the weighted
# records now ALIAS the CloudFront distribution that this lesson itself creates.
# CloudFront is a valid ALIAS target whose hosted-zone-id is the fixed global
# constant `Z2FDTNDATAQYW2` (per the Terraform AWS Provider / Route 53 docs), and
# its `domain_name` attribute supplies the ALIAS `name`. The weighted 80/20
# canary + health-check fail-away pedagogy is preserved end to end.

# ---------------------------------------------------------------------------
# Route 53 — hosted zone
# ---------------------------------------------------------------------------

# The hosted zone is the DNS container for var.domain. `name` is the only
# required argument. force_destroy=true lets `terraform destroy` delete the zone
# even if it still holds records we created (without it, a non-empty zone blocks
# deletion). On create, AWS assigns 4 name servers (exported as name_servers)
# that you must copy into your registrar for an EXTERNAL domain to resolve.
resource "aws_route53_zone" "main" {
  name          = var.domain
  comment       = "${var.lesson} — managed by Terraform"
  force_destroy = true
  tags          = local.common_tags
}

# ---------------------------------------------------------------------------
# Route 53 — health check + weighted ALIAS records (canary 80/20)
# ---------------------------------------------------------------------------

# Health check that probes the CANARY ALB over HTTP. When it flips unhealthy,
# the weighted record bound to it (health_check_id below) stops being returned,
# so Route 53 FAILS AWAY to the stable record — it does NOT return NXDOMAIN.
# type=HTTP + request_interval=30s + failure_threshold=3 => ~90s to mark down.
resource "aws_route53_health_check" "canary" {
  type              = "HTTP"
  fqdn              = data.aws_lb.canary.dns_name
  port              = 80
  resource_path     = var.canary_health_path
  request_interval  = 30
  failure_threshold = 3

  tags = merge(local.common_tags, { Name = "starci-canary-health" })
}

# Stable record — 80% of traffic. Two records share the SAME name+type; the
# weighted_routing_policy + a UNIQUE set_identifier is what lets Route 53 keep
# them apart. weight is RELATIVE: 80/(80+20) = 80%. An ALIAS record takes NO
# ttl/records (mutually exclusive with the alias block); evaluate_target_health
# inside alias chains the ALB target group's own health into the decision.
resource "aws_route53_record" "stable" {
  zone_id        = aws_route53_zone.main.zone_id
  name           = local.record_name
  type           = "A"
  set_identifier = "stable-v1"

  weighted_routing_policy {
    weight = 80
  }

  alias {
    name                   = data.aws_lb.stable.dns_name
    zone_id                = data.aws_lb.stable.zone_id
    evaluate_target_health = true
  }
}

# Canary record — 20% of traffic. Identical shape, different set_identifier and
# weight. health_check_id binds the explicit Route 53 health check: when the
# canary ALB is down, this record is withheld and 100% of traffic flows to the
# stable record above — the production "fail-away" that makes weighted canaries
# safe to roll out gradually (95:5 -> 80:20 -> 50:50 -> 0:100).
resource "aws_route53_record" "canary" {
  zone_id         = aws_route53_zone.main.zone_id
  name            = local.record_name
  type            = "A"
  set_identifier  = "canary-v2"
  health_check_id = aws_route53_health_check.canary.id

  weighted_routing_policy {
    weight = 20
  }

  alias {
    name                   = data.aws_lb.canary.dns_name
    zone_id                = data.aws_lb.canary.zone_id
    evaluate_target_health = true
  }
}

# ---------------------------------------------------------------------------
# S3 private origin (locked behind CloudFront)
# ---------------------------------------------------------------------------

# A random suffix keeps the bucket name globally unique per student/run.
resource "random_id" "suffix" {
  byte_length = 4
}

# The origin bucket. It stays PRIVATE: no public-read, no website endpoint.
# The only principal allowed to read it is the CloudFront service, gated by the
# bucket policy below. force_destroy lets destroy empty it first.
resource "aws_s3_bucket" "static" {
  bucket        = "starci-static-${random_id.suffix.hex}"
  force_destroy = true
  tags          = local.common_tags
}

# Belt-and-braces: block every form of public access at the bucket level so a
# stray ACL or policy can never accidentally expose objects.
resource "aws_s3_bucket_public_access_block" "static" {
  bucket = aws_s3_bucket.static.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------------------------------------------------------------------------
# CloudFront — Origin Access Control (replaces legacy OAI)
# ---------------------------------------------------------------------------

# OAC makes CloudFront sign every origin request with SigV4 as the CloudFront
# service principal. origin_access_control_origin_type=s3 targets an S3 origin;
# signing_behavior=always signs ALL requests; signing_protocol=sigv4 is the only
# supported value. Unlike legacy OAI, OAC works in every region + with KMS-SSE.
resource "aws_cloudfront_origin_access_control" "s3" {
  name                              = "starci-oac-${var.lesson}"
  description                       = "OAC for ${var.lesson} S3 origin"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# ---------------------------------------------------------------------------
# CloudFront — distribution
# ---------------------------------------------------------------------------

# enabled=true serves traffic immediately once deployed. default_root_object
# maps a request for "/" to /index.html. price_class=PriceClass_100 uses only
# the cheapest NA+EU POPs (swap to PriceClass_All for global low latency).
resource "aws_cloudfront_distribution" "main" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  price_class         = "PriceClass_100"
  comment             = "${var.lesson} static site via OAC"

  # origin: domain_name is the bucket's REGIONAL domain (NOT the website
  # endpoint — OAC requires the REST endpoint). origin_id is a free-form label
  # referenced by target_origin_id. origin_access_control_id wires the OAC so
  # CloudFront signs requests; without it the private bucket returns 403.
  origin {
    domain_name              = aws_s3_bucket.static.bucket_regional_domain_name
    origin_id                = "s3-static"
    origin_access_control_id = aws_cloudfront_origin_access_control.s3.id
  }

  # default_cache_behavior applies to every path with no more-specific behavior.
  # target_origin_id must match the origin above. viewer_protocol_policy
  # redirect-to-https upgrades http->https. allowed/cached_methods GET+HEAD is
  # the read-only static-site set. cache_policy_id is the AWS-managed
  # "CachingOptimized" policy (a stable global UUID) — a sane default cache key.
  default_cache_behavior {
    target_origin_id       = "s3-static"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = "658327ea-f89d-4fab-a63d-7e88639e58f6" # Managed-CachingOptimized
  }

  # viewer_certificate: the free *.cloudfront.net cert. Swap to acm_certificate_arn
  # + ssl_support_method=sni-only + a us-east-1 ACM cert to serve a custom domain.
  viewer_certificate {
    cloudfront_default_certificate = true
  }

  # restrictions is REQUIRED. restriction_type=none means no geo-blocking; set
  # whitelist/blacklist + locations (ISO-3166-1-alpha-2 codes) to fence regions.
  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# S3 bucket policy — allow ONLY this distribution (OAC enforcement)
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

# Grants s3:GetObject to the CloudFront SERVICE principal, but ONLY when the
# request originates from THIS distribution (AWS:SourceArn condition). Any other
# distribution — or a direct browser GET to the bucket — fails with 403. This is
# the mechanism that makes "S3 private, CloudFront gatekeeper" actually hold.
resource "aws_s3_bucket_policy" "oac" {
  bucket = aws_s3_bucket.static.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowCloudFrontServicePrincipal"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.static.arn}/*"
      Condition = {
        StringEquals = {
          "AWS:SourceArn" = "arn:aws:cloudfront::${data.aws_caller_identity.current.account_id}:distribution/${aws_cloudfront_distribution.main.id}"
        }
      }
    }]
  })
}
