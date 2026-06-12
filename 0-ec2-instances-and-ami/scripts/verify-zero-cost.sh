#!/usr/bin/env bash
# verify-zero-cost.sh — fail (exit 1) if any billable resource for this lesson
# still exists after `terraform destroy`. Checks instances, AMIs and the
# snapshots backing them SEPARATELY, because a deregistered AMI can leave an
# orphan snapshot that quietly keeps charging.
set -euo pipefail

LESSON="${1:-0-ec2-instances-and-ami}"
FILTER="Name=tag:Lesson,Values=${LESSON}"

instances=$(aws ec2 describe-instances \
  --filters "${FILTER}" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)

images=$(aws ec2 describe-images --owners self \
  --filters "${FILTER}" --query 'Images[].ImageId' --output text)

snapshots=$(aws ec2 describe-snapshots --owner-ids self \
  --filters "${FILTER}" --query 'Snapshots[].SnapshotId' --output text)

if [[ -n "${instances}${images}${snapshots}" ]]; then
  echo "LEAK: instances=[${instances}] images=[${images}] snapshots=[${snapshots}]" >&2
  exit 1
fi

echo "OK: zero resources tagged Lesson=${LESSON}"
