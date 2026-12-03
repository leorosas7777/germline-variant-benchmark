process BENCHMARK_TABLE {
    // Own image: built, tested and scanned in CI (.github/workflows/report-image.yml)
    container 'ghcr.io/leorosas7777/germline-benchmark-report:0.1.1@sha256:04cf5f6bd4730398e7e942e17895406fa581cdce3b15f776a05a3f1e637d2eaa'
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
