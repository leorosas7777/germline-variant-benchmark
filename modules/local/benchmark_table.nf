process BENCHMARK_TABLE {
    // Local build for now; GHCR image pinned by digest in step 6
    container 'ghcr.io/leorosas7777/germline-benchmark-report:0.1.0@sha256:99a2f6e996640767f1e27c1eba192eb2454a8b138343e9ad15ed34d4f01ec09c'
    publishDir "${params.outdir}/benchmark", mode: 'copy'

    input:
    tuple val(callers), path(extended)

    output:
    path "benchmark_stratified.csv",     emit: csv
    path "benchmark_stratified_mqc.tsv", emit: mqc

    script:
    def files = extended instanceof List ? extended : [extended]
    def args  = [callers, files].transpose().collect { c, f -> "--extended ${c}:${f}" }.join(' ')
    """
    happy_strat_table.py ${args} --out-prefix benchmark_stratified
    """
}
