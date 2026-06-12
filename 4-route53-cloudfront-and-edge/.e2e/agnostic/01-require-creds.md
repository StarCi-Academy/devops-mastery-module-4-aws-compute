# E2E — 4-route53-cloudfront-and-edge (agnostic / Terraform)

## What runs offline (no credentials)

```bash
terraform init
terraform fmt -check
terraform validate
```

- `init` downloads the AWS + random providers.
- `fmt -check` confirms canonical formatting (diff=0 with the lesson body).
- `validate` checks the configuration is internally consistent.

All three pass WITHOUT any AWS credentials.

## What requires real AWS credentials (plan/apply)

`terraform plan` and `terraform apply` reach AWS and therefore REQUIRE:

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export AWS_REGION=us-east-1
```

Reason: the configuration reads two EXISTING ALBs via `data "aws_lb"` and the
caller account via `data "aws_caller_identity"`. Data sources are resolved at
plan time by calling the AWS APIs, so without credentials `plan` fails with:

```
Error: reading ELBv2 Load Balancer (starci-alb-stable): no credentials
```

### Prerequisites for a successful apply

1. Two ALBs named `starci-alb-stable` and `starci-alb-canary` must exist
   (created in the previous ELB lesson) — or override `stable_alb_name` /
   `canary_alb_name`.
2. `domain` must be a hosted zone you OWN; for an external registrar, copy the 4
   `name_servers` outputs into the registrar after apply.
3. CloudFront deploy + destroy each take ~15-20 minutes (give `apply`/`destroy`
   a long timeout).

### Verify after apply

```bash
# Via CloudFront (expect HTTP 200, X-Cache: Miss then Hit on 2nd call)
curl -sI "https://$(terraform output -raw cloudfront_domain)/index.html"
# Direct S3 (expect HTTP 403 — OAC enforcement)
curl -sI "https://$(terraform output -raw bucket_name).s3.us-east-1.amazonaws.com/index.html" | head -1
```

### Cleanup

```bash
terraform destroy   # disables + deletes the distribution, records, zone, bucket
```
