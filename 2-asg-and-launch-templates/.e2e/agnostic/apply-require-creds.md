# E2E — 2-asg-and-launch-templates (Terraform, agnostic track)

## Offline (no credentials) — DONE

```bash
terraform fmt -check -diff   # PASS (no diff — already canonical)
terraform init               # PASS — installed hashicorp/aws v5.100.0, wrote .terraform.lock.hcl
terraform validate           # PASS — "Success! The configuration is valid."
```

- `terraform v1.14.2`, provider `hashicorp/aws v5.100.0`.
- `fmt` + `init` + `validate` run with NO AWS credentials.

## Online (apply) — DONE (2026-07-10 fix-pass)

Ran for real on AWS us-east-1 (account `242626138702`). Two real infra gaps were found and fixed in `main.tf` during this pass: (1) the launch template had no `iam_instance_profile`, so the SSM Agent could never register and Flow 4's `aws ssm send-command` failed `InvalidInstanceId` for any instance — fixed by adding `aws_iam_role` + `aws_iam_role_policy_attachment` (`AmazonSSMManagedInstanceCore`) + `aws_iam_instance_profile`, wired into the launch template; (2) once SSM worked, the ASG still never scaled out because the T3 "standard" instances had a CPU credit balance of 0 (burned by the user-data's own `dnf install` at boot), throttling them to baseline — fixed by adding `credit_specification { cpu_credits = "unlimited" }`. Full per-flow evidence is in the lesson's `.e2e/agnostic/flow-*-done.md` files (all six flows now `done`); see `decision.md` for the full narrative.

## Online (apply) — REQUIRE-CREDS (superseded — kept for history)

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

Status: offline gate PASS; online apply DONE for real (see section above) — no longer pending credentials.
