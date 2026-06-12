# outputs.tf — values printed after apply (read with `terraform output`).
output "zone_id" {
  description = "Route 53 hosted zone ID holding the weighted records."
  value       = aws_route53_zone.main.zone_id
}

output "name_servers" {
  description = "The 4 NS records to paste into your registrar for an EXTERNAL domain to resolve."
  value       = aws_route53_zone.main.name_servers
}

output "record_fqdn" {
  description = "Fully-qualified name the weighted 80/20 records answer for."
  value       = aws_route53_record.stable.fqdn
}

output "cloudfront_domain" {
  description = "The d111111abcdef8.cloudfront.net domain to curl once the distribution is Deployed."
  value       = aws_cloudfront_distribution.main.domain_name
}

output "bucket_name" {
  description = "Private S3 origin bucket name (reachable only through CloudFront)."
  value       = aws_s3_bucket.static.bucket
}
