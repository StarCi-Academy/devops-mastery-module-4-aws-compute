#!/usr/bin/env bash
# verify-zero-cost.sh — fail (exit 1) if any billable resource for this lesson
# still exists after `terraform destroy`. Interface VPC endpoints bill per hour,
# so we check instances AND endpoints separately to catch an orphan endpoint
# that would quietly keep charging.
set -euo pipefail

LESSON="${1:-5-connect-to-ec2-ssm-session-manager}"
FILTER="Name=tag:Lesson,Values=${LESSON}"

instances=$(aws ec2 describe-instances \
  --filters "${FILTER}" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)

endpoints=$(aws ec2 describe-vpc-endpoints \
  --filters "${FILTER}" --query 'VpcEndpoints[].VpcEndpointId' --output text)

if [[ -n "${instances}${endpoints}" ]]; then
  echo "LEAK: instances=[${instances}] endpoints=[${endpoints}]" >&2
  exit 1
fi

echo "OK: zero resources tagged Lesson=${LESSON}"
