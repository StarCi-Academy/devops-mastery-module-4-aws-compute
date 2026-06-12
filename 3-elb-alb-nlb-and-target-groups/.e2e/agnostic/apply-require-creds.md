# E2E — 3-elb-alb-nlb-and-target-groups (Terraform, agnostic track)

## Offline (no credentials) — DONE

```bash
terraform fmt -check -diff   # PASS (no diff — already canonical)
terraform init               # PASS — installed hashicorp/aws v5.100.0, wrote .terraform.lock.hcl
terraform validate           # PASS — "Success! The configuration is valid."
```

- `terraform v1.14.2`, provider `hashicorp/aws v5.100.0`.
- `fmt` + `init` + `validate` run with NO AWS credentials (Flows 1-2 in the body).

## Online (apply) — REQUIRE-CREDS

`terraform plan` / `apply` create REAL AWS resources (one internet-facing
application ALB with two HTTP target groups + a path `/api/*` listener rule, one
network NLB on TCP :5432 with a TCP target group preserving the client IP + a
static Elastic IP via subnet_mapping, two `t3.micro` nginx EC2s, and two security
groups) and therefore need:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- (optional) `AWS_REGION` / `-var region=...`

```bash
export AWS_ACCESS_KEY_ID=...      # PowerShell: $env:AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY=...
terraform plan                   # expect: Plan: 14 to add, 0 to change, 0 to destroy.
terraform apply -auto-approve
# ... lab: curl path routing, nc the NLB, break the health-check path ...
terraform destroy -auto-approve  # expect: Destroy complete! Resources: 14 destroyed.
```

Pass criteria when creds are supplied:

- **Flow 3 (apply):** `apply` -> `alb_dns_name`, `nlb_dns_name`, `tg_api_arn`,
  `tg_web_arn`, `tg_tcp_arn`, `nlb_eip_allocation` outputs non-empty;
  `Apply complete! Resources: 14 added`.
- **Flow 4 (ALB path routing):** after `aws elbv2 wait target-in-service`,
  `curl http://<alb_dns>/` returns `served by web` (tg-web via default_action) and
  `curl http://<alb_dns>/api/health` returns `{"status":"healthy","tier":"api"}`
  (tg-api via the `/api/*` rule). Same DNS, two paths, two backends.
- **Flow 5 (NLB preserve client IP):** `nc -vz -w 5 <nlb_dns> 5432` succeeds
  because the backend SG allows `:5432` from the real client CIDR (`0.0.0.0/0`).
  Narrowing that ingress to the VPC CIDR only makes the same handshake time out —
  proving the preserve_client_ip gotcha (backend sees the original client IP).
- **Flow 6 (failure mode):**
  `aws elbv2 modify-target-group --target-group-arn <tg_api> --health-check-path /wrong`
  makes the api box 404 on the probe; after ~40s
  `describe-target-health` shows `"unhealthy"` and
  `curl -o /dev/null -w "%{http_code}" http://<alb_dns>/api/health` returns `503`.
  Reverting the path to `/api/health` recovers the target to `healthy` and 200.
- **Cleanup:** `destroy` removes the ALB, NLB, both EIP-bound mappings, all target
  groups, listeners, the rule, both EC2s, and both SGs (zero orphans);
  `aws elbv2 describe-load-balancers --query 'LoadBalancers[?contains(LoadBalancerName,`starci`)]'`
  returns `[]`.

Status: offline gate PASS; online apply pending lab credentials (require-creds).
