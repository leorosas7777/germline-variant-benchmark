# germline-variant-benchmark

[![ci](https://github.com/leorosas7777/germline-variant-benchmark/actions/workflows/ci.yml/badge.svg)](https://github.com/leorosas7777/germline-variant-benchmark/actions/workflows/ci.yml) [![report-image](https://github.com/leorosas7777/germline-variant-benchmark/actions/workflows/report-image.yml/badge.svg)](https://github.com/leorosas7777/germline-variant-benchmark/actions/workflows/report-image.yml)

A reproducible Nextflow (DSL2) pipeline for germline small-variant calling, benchmarked against the
GIAB HG002 truth set. It runs the same code on a laptop (Docker), in GitHub Actions (tiny test data)
and on AWS Batch (full chromosome 20), and compares **GATK HaplotypeCaller** and **DeepVariant**
with **hap.py**.

This is a **method-validation** project (like calibrating a scale against a known weight), not a
disease study. HG002 is a consented reference sample; no clinical interpretation is made.

**Question:** how well does each caller detect SNVs and small indels (recall, precision, F1, overall
and in difficult genomic regions), and what does a cloud run cost?

## Headline results

HG002, chromosome 20, GRCh38, ~35x Illumina NovaSeq PCR-free, GIAB v5.0q truth, PASS calls,
inside the GIAB benchmark regions. 95 % Wilson confidence intervals for recall in brackets.

| Caller | Type | Truth variants | Recall | Precision | F1 |
|---|---|---:|---|---:|---:|
| DeepVariant | SNP | 75,944 | 0.9910 [0.9903–0.9916] | 0.9974 | **0.9942** |
| GATK HC | SNP | 75,944 | 0.9891 [0.9883–0.9898] | 0.9926 | 0.9908 |
| DeepVariant | INDEL | 18,252 | 0.9500 [0.9468–0.9531] | 0.9812 | **0.9653** |
| GATK HC | INDEL | 18,249 | 0.9232 [0.9192–0.9269] | 0.9667 | 0.9444 |

**Cost and time on AWS Batch (us-east-2, On-Demand):**

| Item | Value |
|---|---|
| Measured: BWA-MEM2 index build + 2 full chr20 runs (Cost Explorer, usage before credits) | **USD 2.65** |
| Estimated: one full chr20 run reusing the index | ≈ USD 0.6–0.7 |
| Estimated: one-off BWA-MEM2 index build | ≤ USD 1.3 |
| Wall time of a full chr20 run (index reused, 14/14 tasks, 0 failures) | 50 min 32 s |

The per-item split is an estimate from instance-hours by instance type (Batch may pack several
tasks on one instance and keeps it alive a few minutes after the queue drains). Spot was not
available in the account, so these figures are an upper bound.

## Results by genomic context

F1 per stratum (GIAB v3.6 stratifications). `n` = truth variants in the stratum.

| Stratum | SNP n | SNP F1 DV | SNP F1 GATK | INDEL n | INDEL F1 DV | INDEL F1 GATK |
|---|---:|---:|---:|---:|---:|---:|
| Not in any difficult region | 62,110 | 0.9995 | 0.9983 | 3,743 | 0.9984 | 0.9969 |
| All difficult regions | 13,834 | 0.9695 | 0.9565 | 14,518 | 0.9566 | 0.9306 |
| Homopolymers (≥7 bp) | 3,332 | 0.9807 | 0.9682 | 10,001 | 0.9687 | 0.9244 |
| Tandem repeats | 3,507 | 0.9423 | 0.9362 | 4,115 | 0.9238 | **0.9402** |
| Segmental duplications | 1,232 | 0.9757 | 0.9541 | 186 | 0.9513 | 0.9283 |
| Low mappability | 2,980 | 0.9311 | 0.8973 | 388 | 0.8315 | 0.8043 |
| GC < 15 % | 146 | 0.8622 | 0.8632 | 131 | 0.8268 | 0.8275 |
| GC > 85 % | 15 | 1.0000 | 0.9524 | 12 | 1.0000 | 1.0000 |

Full table with counts and confidence intervals: produced by the pipeline as
`benchmark/benchmark_stratified.csv`.

**Reading the results**

- **Easy regions are solved.** Outside difficult regions both callers exceed F1 0.996. The
  differences live in difficult regions, which hold ~80 % of the chr20 truth indels but only ~18 %
  of the SNPs. That is why indels separate the callers more than SNPs.
- **DeepVariant's indel advantage comes mostly from homopolymers** (recall 0.957 vs 0.896,
  non-overlapping CIs).
- **Exception: indels in tandem repeats favour GATK** (recall 0.918 [0.909–0.926] vs 0.888
  [0.878–0.897]). There is no single winner in every context.
- **GATK's lower SNP precision is partly a setup choice.** GATK calls are unfiltered (no VQSR or
  hard filters), so the comparison is DeepVariant's default output vs raw HaplotypeCaller output
  (559 vs 197 SNP false positives).
- **Small strata are not interpretable.** GC > 85 % has 12–15 variants; its CIs span ~0.6–1.0.
- **Scale matters.** On the 1 Mb CI region GATK scored higher than DeepVariant; on the whole of
  chr20 the order reverses. The CI region tests that the pipeline works, not which caller is better.

## Pipeline

```mermaid
flowchart LR
    A["FASTQ<br/>HG002 chr20"] --> B["fastp<br/>QC + trimming"]
    B --> C["BWA-MEM2<br/>alignment"]
    C --> D["GATK<br/>MarkDuplicates"]
    D --> E["samtools<br/>sort + index"]
    E --> F["GATK<br/>HaplotypeCaller"]
    E --> G["DeepVariant"]
    F --> H["bcftools norm"]
    G --> I["bcftools norm"]
    H --> J["hap.py / vcfeval<br/>vs GIAB truth"]
    I --> K["hap.py / vcfeval<br/>vs GIAB truth"]
    J --> L["benchmark table<br/>(own image, Wilson CIs)"]
    K --> L
    L --> M["MultiQC report"]
    R["GRCh38 GIABv3<br/>.fai .dict BWA index"] -.-> C
    R -.-> F
    R -.-> G
```

- One process per tool in `modules/local/` (13 modules), each in its own container.
- Profiles: `docker` (laptop), `test` (1 Mb region of chr20, used by CI), `awsbatch` (cloud).
- The BWA-MEM2 index can be built by the pipeline or reused with `--bwa_index` (built once on AWS,
  23 min, ~70 GB RAM peak, then stored in S3).

## Where it runs

```mermaid
flowchart TB
    subgraph GH["GitHub"]
        R["repo (main protected)"] --> CI["Actions: lint + nf-test<br/>on every push and PR"]
        R --> IMG["Actions: build, test, Trivy scan<br/>report image → GHCR"]
    end
    subgraph AWS["AWS us-east-2 (Terraform)"]
        Q["Batch queue"] --> HEAD["Nextflow head job<br/>(orchestrator)"]
        HEAD --> CE["Compute environment<br/>On-Demand m6i / r6i, min 0 vCPU"]
        CE <--> S3["S3: inputs, work dir,<br/>results, BWA index"]
        CE --> CW["CloudWatch logs"]
    end
    L["laptop: scripts/run_full.sh"] -->|submits| Q
    HEAD -->|monitoring| SP["Seqera Platform<br/>(Wave + Fusion)"]
    HEAD -->|pulls code by commit SHA| R
```

## Engineering decisions

| Decision | Why |
|---|---|
| Own Nextflow DSL2 pipeline, one module per tool | Shows the design end to end; each step is testable and replaceable. |
| Every image pinned by version **and digest** (laptop/CI) | Same bytes every run; `latest` is never used. |
| Own report image: slim base, pinned deps, non-root, Trivy scan, GHCR | Only the custom code needs a custom image; third-party tools use upstream images. |
| hap.py with `vcfeval` engine + GIAB stratifications | Standard GA4GH benchmarking method; handles different representations of the same variant. |
| `bcftools norm -m -any` before benchmarking | Splits multi-allelic records so both callers are compared on the same footing. |
| Wilson confidence intervals | Shows when a difference between callers is real and when a stratum is too small to say. |
| nf-test with thresholds, not snapshots | Results may drift slightly across tool versions; thresholds catch real regressions. |
| Nextflow head job inside AWS Batch | Laptop SSO credentials expire mid-run; the head job runs with its own IAM role. |
| Compute environment with `min_vcpus = 0` | No idle instances: the cost is zero when nothing runs. |
| 100 GB encrypted gp3 root disk (launch template) | GATK + DeepVariant images alone take ~16 GB; the default disk was a risk. |
| BWA-MEM2 index built once and reused from S3 | Index build is the single most expensive step (~half the measured cost). |
| rtg memory set from `task.memory` (`RTG_MEM`) | rtg sizes its heap from the host RAM and ignores container limits; it was OOM-killed (exit 137 hidden behind exit 1). |
| Launches pinned to a commit SHA | A run can always be traced back to the exact code. |
| Least-privilege IAM (head role can only pass the job role) | Limits what a compromised job could do. |

## Reproducibility

- Results are **identical** on the laptop, in CI and on AWS for the test region, and identical between
  the two full AWS runs.
- On AWS, images are referenced by the same **tag without digest**, because Wave (which adds Fusion
  to each image) does not accept digests. Mitigation: immutable tags from BioContainers/GHCR,
  digests documented in the modules, and identical results across environments.

| Tool | Version | Image |
|---|---|---|
| fastp | 1.3.6 | `quay.io/biocontainers/fastp:1.3.6--h43da1c4_0` |
| BWA-MEM2 + samtools | — | `community.wave.seqera.io/library/bwa-mem2_htslib_samtools:db98f81f55b64113` |
| samtools | 1.24 | `quay.io/biocontainers/samtools:1.24--h9dcdb79_1` |
| GATK | 4.6.2.0 | `broadinstitute/gatk:4.6.2.0` |
| DeepVariant | 1.10.0 (WGS model) | `google/deepvariant:1.10.0` |
| bcftools | 1.24 | `quay.io/biocontainers/bcftools:1.24--h118bc1c_4` |
| hap.py + rtg-tools | 0.3.15 + 3.13 | `community.wave.seqera.io/library/hap.py_rtg-tools:5de06c00cb4eb89f` |
| MultiQC | 1.35 | `quay.io/biocontainers/multiqc:1.35--pyhdfd78af_2` |
| Report (own) | 0.1.1 | `ghcr.io/leorosas7777/germline-benchmark-report:0.1.1` |
| Nextflow | 26.10.5 | `nextflow/nextflow:26.10.5` (head job) |

## Data

| Input | Source |
|---|---|
| Reads | HG002 NovaSeq PCR-free chr20 BAM from the [DeepVariant case-study data](https://storage.googleapis.com/deepvariant/case-study-testdata/HG002.novaseq.pcr-free.35x.dedup.grch38_no_alt.chr20.bam), name-collated and converted to FASTQ (9,462,450 pairs) |
| Reference | [GRCh38 GIABv3 no-alt analysis set](https://ftp-trace.ncbi.nlm.nih.gov/ReferenceSamples/giab/release/references/GRCh38/) |
| Truth | [GIAB HG002 v5.0q small variants, GRCh38](https://ftp-trace.ncbi.nlm.nih.gov/ReferenceSamples/giab/release/AshkenazimTrio/HG002_NA24385_son/v5.0q/) + benchmark BED |
| Stratifications | [GIAB genome stratifications v3.6](https://ftp-trace.ncbi.nlm.nih.gov/ReferenceSamples/giab/release/genome-stratifications/v3.6/) (8 selected) |
| CI test data | 1 Mb of chr20 (`chr20:10,000,000–11,000,000`), published as release [`testdata-v1`](https://github.com/leorosas7777/germline-variant-benchmark/releases/tag/testdata-v1) |

Checksums were verified on download. Data are not versioned in the repository.

## Usage

Requirements: Java 17+, Nextflow ≥ 26.10, Docker.

```bash
# Small end-to-end run on the CI test region (laptop)
nextflow run main.nf -profile test,docker

# Tests
nf-test test
```

AWS (requires your own account):

```bash
cd infra && terraform init && terraform apply   # S3, IAM, Batch
scripts/preflight.sh                            # session, queue, token checks
scripts/run_full.sh                             # full chr20 via a Nextflow head job on Batch
```

`run_full.sh` reads `RUN_NAME`, `REV` (commit SHA, must be pushed) and optionally `BWA_INDEX`
(S3 prefix of a prebuilt index).

## Repository layout
## Limitations

- **Chromosome 20 only.** Results may not hold genome-wide.
- **GIAB v5.0q is a draft release** of the HG002 benchmark.
- **About 1.7 % of read pairs were dropped** (mate mapped to another chromosome). Reads were selected
  from a BAM aligned to a slightly different GRCh38 build.
- **No BQSR, and no post-calling filtering for GATK.** Comparison is against raw HaplotypeCaller
  calls.
- **Simple read group.** Single sample, single lane.
- **hap.py 0.3.15 is unmaintained** (Python 2.7). Alternatives: rtg vcfeval directly, vcfdist,
  aardvark.
- **Small strata** (GC extremes) have very wide confidence intervals.
- **Partial unit-test coverage.** Module tests cover 3 of 13 modules; the pipeline test covers the
  rest end to end.
- **Platform and pricing.** The report image is amd64 only, and costs are On-Demand (an upper bound
  versus spot).

## Possible extensions

Genome-wide run; GATK hard filters or VQSR for a fairer comparison; per-caller annotation with
Ensembl VEP + ClinVar (as a capability demo, not a clinical interpretation); CI check that AWS image
tags match the module digests.

## License

MIT
