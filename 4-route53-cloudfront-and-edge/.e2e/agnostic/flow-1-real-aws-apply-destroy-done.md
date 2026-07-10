# E2E Real AWS Apply + Destroy — flow-1

**Lesson:** `.repo/devops-mastery-module-4-aws-compute/4-route53-cloudfront-and-edge`
**Cloud:** AWS (us-east-1)
**Date:** 2026-07-10
**Status:** done (apply OK + destroy OK + state empty)

Full write-up (bug fix, prerequisite stack, per-flow verification, destroy proof)
lives at `.mount/data/courses/2-devops-mastery/modules/3-aws-compute/contents/4-route53-cloudfront-and-edge/.e2e/agnostic/flow-2-real-aws-apply-destroy-done.md`.

Summary:
- Fixed a real bug in `main.tf`: `data.aws_lb.stable`/`data.aws_lb.canary` were referenced but never declared (undeclared-resource reference, blocks even `terraform validate`). Added `data "aws_lb" "stable"` / `data "aws_lb" "canary"` using the existing `var.stable_alb_name` / `var.canary_alb_name`.
- Stood up a scratch (non-lesson) prerequisite stack for the two ALBs this lesson's `data "aws_lb"` expects (`starci-alb-stable` / `starci-alb-canary`) — the ELB lesson only ever created a single ALB named `starci-alb`, so those two named ALBs did not exist in the account. Scratch stack destroyed after this lesson's e2e.
- `terraform apply` created all 10 real resources (Route 53 zone, weighted ALIAS records, health check, S3 bucket + policy + OAC, CloudFront distribution).
- All 4 body flows verified against real AWS (flow 1's public NS/dig check substituted with the AWS-side `name_servers` output + `route53 test-dns-answer`, since the lab domain is not registered with a real registrar).
- `terraform destroy` removed all 10 resources; the scratch prerequisite stack's 12 resources were also destroyed. Verified zero: no hosted zones, no CloudFront distributions, no `stable`/`canary` ALBs, no `starci-static-*` S3 buckets remain.
