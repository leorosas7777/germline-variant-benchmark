#!/usr/bin/env bash
# Run before every launch: everything should print 0, none or set.
set -uo pipefail
QUEUE="${1:-germline-vb-queue}"
echo "== AWS session"; aws sts get-caller-identity --query Arn --output text || echo "EXPIRED: aws login --profile default"
echo "== Local Nextflow"; pgrep -af "nextflow run" || echo "none (OK)"
echo "== Batch jobs in $QUEUE"
for s in SUBMITTED PENDING RUNNABLE STARTING RUNNING; do
  echo "  $s: $(aws batch list-jobs --job-queue "$QUEUE" --job-status $s --query 'length(jobSummaryList)')"
done
echo "== Stopped hosts (Billing controls)"
aws ec2 describe-instances --filters Name=instance-state-name,Values=stopped,stopping \
  --query 'length(Reservations[].Instances[])'
echo "== Seqera token"; [[ -n "${TOWER_ACCESS_TOKEN:-}" ]] && echo "set" || echo "MISSING"
