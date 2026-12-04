#!/usr/bin/env bash
# Full chr20 run on AWS Batch (step 8).
# First run builds the BWA-MEM2 index (published to s3://<bucket>/reference/bwamem2/).
# Later runs: BWA_INDEX=s3://<bucket>/reference/bwamem2 scripts/run_full.sh
set -euo pipefail

B=s3://germline-vb-201507414770
D=$B/data/full
OUT=$B/results/${RUN_NAME:-full-chr20}
REF=GRCh38_GIABv3_no_alt_analysis_set_maskedGRC_decoys_MAP2K3_KMT2C_KCNJ18
REV="${REV:-$(git rev-parse HEAD)}"

# The head job clones the repo at REV: it must already be on GitHub
git fetch -q origin
[[ -n "$(git branch -r --contains "$REV")" ]] || { echo "ERROR: $REV is not pushed"; exit 1; }

EXTRA=()
[[ -n "${BWA_INDEX:-}" ]] && EXTRA+=(--bwa_index "$BWA_INDEX")

exec scripts/launch_head.sh "${RUN_NAME:-full-chr20}" leorosas7777/germline-variant-benchmark "$REV" \
  --reads_r1 "$D/reads/HG002_chr20_R1.fastq.gz" \
  --reads_r2 "$D/reads/HG002_chr20_R2.fastq.gz" \
  --fasta "$D/reference/${REF}.fasta" \
  --calling_regions chr20 \
  --truth_vcf "$D/truth/HG002_GRCh38_v5.0q_smvar.vcf.gz" \
  --truth_bed "$D/truth/HG002_GRCh38_v5.0q_smvar.benchmark.bed" \
  --stratifications_tsv "$D/stratifications/selected-stratifications.tsv" \
  --outdir "$OUT" \
  -with-trace "$OUT/pipeline_info/trace.tsv" \
  -with-report "$OUT/pipeline_info/report.html" \
  -with-timeline "$OUT/pipeline_info/timeline.html" \
  "${EXTRA[@]}"
