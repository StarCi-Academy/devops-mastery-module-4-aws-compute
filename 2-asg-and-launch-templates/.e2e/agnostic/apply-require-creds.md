# E2E — 2-asg-and-launch-templates (Terraform, agnostic track)

## Offline (no credentials) — DONE

```bash
terraform fmt -check -diff   # PASS (no diff — already canonical)
terraform init               # PASS — installed hashicorp/aws v5.100.0, wrote .terraform.lock.hcl
terraform validate           # PASS — "Success! The configuration is valid."
```

- `terraform v1.14.2`, provider `hashicorp/aws v5.100.0`.
- `fmt` + `init` + `validate` run with NO AWS credentials.

## Online (apply) — REQUIRE-CREDS

`terraform plan` / `apply` create REAL AWS resources (one launch template, one
Auto Scaling Group launching 2× `t3.micro`, a target-tracking scaling policy
with its two auto-created CloudWatch alarms, and a terminating lifecycle hook)
and therefore need:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- (optional) `AWS_REGION` / `-var region=...`

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
terraform plan
terraform apply -auto-approve
# ... lab: generate load, observe scale-out, trigger drain, run instance-refresh ...
terraform destroy -auto-approve
```

Pass criteria when creds are supplied:
- `apply` -> `launch_template_id`, `asg_name`, `scaling_policy_arn`,
  `lifecycle_hook_name` outputs non-empty; `asg_subnets` lists >= 2 subnets.
- `describe-auto-scaling-groups` returns `desired_capacity` instances `InService`
  within ~3 min, spread across >= 2 AZs.
- `describe-policies` shows the target-tracking policy with TWO alarms
  (AlarmHigh + AlarmLow) auto-created.
- Driving CPU above the target value scales the fleet out (up to `max_size`).
- `set-desired-capacity 1` parks the retired instance in `Terminating:Wait`
  (the lifecycle hook); `complete-lifecycle-action CONTINUE` lets it terminate.
- `start-instance-refresh --preferences MinHealthyPercentage=90` reaches state
  `Successful` without dropping below 90% healthy.
- `destroy` removes the ASG, template, policy, alarms, and hook (zero orphans).

Status: offline gate PASS; online apply pending lab credentials (require-creds).
