# E2E — 5-connect-to-ec2-ssm-session-manager (Terraform, agnostic track)

## Offline (no credentials) — DONE

```bash
terraform fmt -check -recursive   # PASS (exit 0)
terraform init -backend=false
terraform validate                # PASS — "Success! The configuration is valid." (exit 0)
```

- `terraform v1.14.2`, provider `hashicorp/aws v5.100.0`.
- `fmt -check` + `init -backend=false` + `validate` run with NO AWS credentials.

## Online (apply) — REQUIRE-CREDS

`terraform plan` / `apply` create REAL AWS resources (a VPC + private subnet,
an IAM role/profile with `AmazonSSMManagedInstanceCore`, one `t3.micro` EC2 with
NO public IP and NO SSH key, and 3 interface VPC endpoints) and therefore need:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- (optional) `AWS_REGION` / `-var region=...`

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
terraform plan
terraform apply -auto-approve
# Wait ~1-2 min for the SSM Agent to register, then:
aws ssm start-session --target "$(terraform output -raw instance_id)"
# ... lab ...
terraform destroy -auto-approve
bash scripts/verify-zero-cost.sh 5-connect-to-ec2-ssm-session-manager   # -> "OK: zero resources ..."
```

Pass criteria when creds are supplied:
- `apply` -> `instance_id`, `instance_profile_name`, `private_subnet_id`, `ssm_endpoint_ids` outputs non-empty.
- `aws ssm describe-instance-information` lists the instance with `PingStatus=Online`.
- `aws ssm start-session --target <id>` opens an interactive shell (NO public IP, NO port 22).
- `destroy` + `verify-zero-cost.sh` exit 0 (no orphan instance / endpoint).

Status: offline gate PASS; online apply pending lab credentials (require-creds).
