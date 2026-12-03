#!/usr/bin/env bash
# Submit a Nextflow head job (the orchestrator) to AWS Batch.
# The laptop only submits; it can be shut down afterwards.
#
# Usage:  scripts/launch_head.sh <run-name> <pipeline> <revision> [nextflow args...]
# Resume: RESUME_ID=<session-id> scripts/launch_head.sh ...
set -euo pipefail

NAME="${1:?Usage: $0 <run-name> <pipeline> <revision> [nextflow args...]}"
PIPELINE="${2:?missing pipeline}"
REVISION="${3:?missing revision}"
shift 3
RESUME_ID="${RESUME_ID:-}"

QUEUE="germline-vb-queue"
JOBDEF="germline-vb-nextflow-head"
CONFIG="conf/awsbatch.config"

# ---- Preflight ----
[[ -n "${TOWER_ACCESS_TOKEN:-}" ]] || { echo "ERROR: TOWER_ACCESS_TOKEN not set"; exit 1; }
[[ -f "$CONFIG" ]] || { echo "ERROR: missing $CONFIG (run from repo root)"; exit 1; }
aws sts get-caller-identity >/dev/null 2>&1 || { echo "ERROR: AWS session expired: aws login --profile default"; exit 1; }

# Extra Nextflow args, quoted safely for the remote shell
EXTRA_ARGS=$(printf '%q ' "$@")

# ---- Script run inside the head container (escaped \$ expands there) ----
RUN_SCRIPT=$(cat <<EOF
set -euo pipefail
cd /tmp
echo "\$CFG_B64" | base64 -d > awsbatch.config
df -h / || true
RESUME_FLAG=""
if [ -n "${RESUME_ID}" ]; then
  # Recreate the local history entry so -resume <id> finds the S3 cloud cache
  mkdir -p .nextflow
  printf '2026-01-01 00:00:00\t-\tprevious_run\tERR\t-\t%s\tnextflow run\n' "${RESUME_ID}" > .nextflow/history
  RESUME_FLAG="-resume ${RESUME_ID}"
fi
# On exit, print run history (includes the SESSION ID needed to resume)
trap 'nextflow log || true' EXIT
nextflow run ${PIPELINE} -r ${REVISION} -c awsbatch.config ${EXTRA_ARGS} \$RESUME_FLAG
EOF
)

CFG_B64=$(base64 -w0 "$CONFIG")
RUN_B64=$(printf '%s\n' "$RUN_SCRIPT" | base64 -w0)

OVERRIDES=$(mktemp)
trap 'rm -f "$OVERRIDES"' EXIT   # holds the token: always delete
cat > "$OVERRIDES" <<EOF
{
  "command": ["bash","-c","echo \"\$RUN_B64\" | base64 -d > /tmp/run.sh && bash /tmp/run.sh"],
  "environment": [
    {"name":"CFG_B64","value":"$CFG_B64"},
    {"name":"RUN_B64","value":"$RUN_B64"},
    {"name":"TOWER_ACCESS_TOKEN","value":"$TOWER_ACCESS_TOKEN"}
  ]
}
EOF

JOB=$(aws batch submit-job --job-name "$NAME" --job-queue "$QUEUE" \
  --job-definition "$JOBDEF" --container-overrides "file://${OVERRIDES}" \
  --query jobId --output text)
echo "Head job submitted: $JOB ($NAME: $PIPELINE @ $REVISION)"
