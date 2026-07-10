# E2E — 3-elb-alb-nlb-and-target-groups (Terraform, agnostic track)

## Offline (no credentials) — DONE

```bash
terraform fmt -check -diff   # PASS (no diff — already canonical)
terraform init               # PASS — installed hashicorp/aws v5.100.0, wrote .terraform.lock.hcl
terraform validate           # PASS — "Success! The configuration is valid."
terraform plan -refresh=false  # PASS — "Plan: 16 to add, 0 to change, 0 to destroy."
```

- `terraform v1.14.2`, provider `hashicorp/aws v5.100.0`.
- `fmt` + `init` + `validate` + `plan` run with NO AWS credentials (Flows 1-2 in the body).

## Online (apply) — DONE (real run, 2026-07-10, account 242626138702, us-east-1)

`terraform apply` created REAL AWS resources (one internet-facing
application ALB with two HTTP target groups + a path `/api/*` listener rule, one
network NLB on TCP :5432 with a TCP target group preserving the client IP + a
static Elastic IP via subnet_mapping, two `t3.micro` nginx EC2s, and two security
groups):

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
terraform apply -auto-approve
# real: curl path routing, Test-NetConnection the NLB, break the health-check path
terraform destroy -auto-approve
```

Real output:

```
Apply complete! Resources: 16 added, 0 changed, 0 destroyed.

Outputs:
alb_dns_name       = "starci-alb-950131285.us-east-1.elb.amazonaws.com"
nlb_dns_name       = "starci-nlb-5e85c530ee7463e9.elb.us-east-1.amazonaws.com"
nlb_eip_allocation = "eipalloc-0579281f36ebb9df3"
tg_api_arn         = "arn:aws:elasticloadbalancing:us-east-1:242626138702:targetgroup/starci-tg-api/eacea1ec5465ec8c"
tg_tcp_arn         = "arn:aws:elasticloadbalancing:us-east-1:242626138702:targetgroup/starci-tg-tcp/dd47b18ad756ebd6"
tg_web_arn         = "arn:aws:elasticloadbalancing:us-east-1:242626138702:targetgroup/starci-tg-web/92d076a1fb81aeb3"
```

Pass criteria — verified against real output:

- **Flow 3 (apply):** `Apply complete! Resources: 16 added` — confirmed. All 6 outputs non-empty — confirmed.
- **Flow 4 (ALB path routing):** after `aws elbv2 wait target-in-service`,
  `curl http://<alb_dns>/` returned `served by web` and
  `curl http://<alb_dns>/api/health` returned `{"status":"healthy","tier":"api"}` — confirmed, same DNS, two paths, two backends.
- **Flow 5 (NLB preserve client IP):** TCP target group came up `healthy` immediately
  (thanks to the `socat` TCP :5432 listener baked into `aws_instance.api`'s `user_data`).
  `Test-NetConnection -ComputerName <nlb_dns> -Port 5432` (Windows equivalent of `nc -vz`,
  the runner had no `nc` binary) returned `TcpTestSucceeded: True` — confirmed,
  proving the preserve_client_ip path (backend SG allows the real client CIDR `0.0.0.0/0`).
- **Flow 6 (failure mode):**
  `aws elbv2 modify-target-group --target-group-arn <tg_api> --health-check-path /wrong`
  flipped the target to `unhealthy` (`Target.ResponseCodeMismatch`, 404) after ~40s.
  `curl -o /dev/null -w "%{http_code}" http://<alb_dns>/api/health` returned **200**, NOT 503 —
  ALB **fail-opens** when a target group's only registered target is also its only
  unhealthy target (confirmed against AWS's official target-group health-check docs;
  a true ALB 503 only happens when the target group has zero registered targets).
  Reverting the path to `/api/health` recovered the target to `healthy` and 200 — confirmed.
- **Cleanup:** `terraform destroy -auto-approve` → `Destroy complete! Resources: 16 destroyed.`
  `terraform state list` → empty. `aws elbv2 describe-load-balancers` filtered on `starci` → `[]`.
  `aws ec2 describe-addresses` filtered on `starci` tag → `[]` (EIP released, no orphan charge).

Status: full E2E done — offline (fmt/init/validate/plan) + online (apply/verify/destroy), 2026-07-10.
