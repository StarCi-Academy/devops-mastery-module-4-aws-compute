# E2E — 0-ec2-instances-and-ami (Terraform, agnostic track)

## Offline (no credentials) — DONE

```bash
terraform fmt -recursive   # PASS (main.tf reformatted)
terraform init -backend=false
terraform validate         # PASS — "Success! The configuration is valid."
```

- `terraform v1.14.2`, provider `hashicorp/aws v5.100.0`.
- `fmt` + `init -backend=false` + `validate` run with NO AWS credentials.

## Online (apply) — DONE (real AWS, verified 2026-07-10)

`terraform plan` / `apply` create REAL AWS resources (one `t3.micro` EC2
instance + one custom AMI + its backing EBS snapshot) and therefore need:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- (optional) `AWS_REGION` / `-var region=...`

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
terraform plan
terraform apply -auto-approve
# ... lab ...
terraform destroy -auto-approve
bash scripts/verify-zero-cost.sh 0-ec2-instances-and-ami   # -> "OK: zero resources ..."
```

Pass criteria when creds are supplied:
- `apply` -> `instance_id`, `public_ip`, `root_volume_id`, `golden_ami_id` outputs non-empty.
- instance reaches `running`; nginx bootstrap (user_data) serves on :80.
- `aws_ami_from_instance.golden` reaches state `available` within ~5 min.
- `destroy` + `verify-zero-cost.sh` exit 0 (no orphan instance / AMI / snapshot).

Status: offline gate PASS; online apply/destroy run for real against AWS account
242626138702 (us-east-1) on 2026-07-10 — instance `i-091c8681bfb4db505` +
golden AMI `ami-0fb11c94a7ef6e9d8` created, verified, then destroyed cleanly
(zero orphan resources). Full commands + real output logged at
`.mount/data/courses/2-devops-mastery/modules/3-aws-compute/contents/0-ec2-instances-and-ami/.e2e/agnostic/flow-3-apply-done.md`,
`flow-4-imdsv2-done.md`, `flow-5-cpu-credit-throttle-done.md`,
`flow-cleanup-destroy-done.md`.
