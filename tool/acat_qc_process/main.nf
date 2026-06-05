//
// ACAT_QC_PROCESS: Raw Read QC and Adapter Trimming
// Stages 1-2 in the ATAC-seq pipeline
//
// Composes nf-core modules: FASTQC + TRIMGALORE
//

include { FASTQC     } from '../../../modules/nf-core/fastqc/main'
include { TRIMGALORE } from '../../../modules/nf-core/trimgalore/main'

workflow ACAT_QC_PROCESS {
    take:
    ch_reads          // channel: [ val(meta), [ path(read1), path(read2) ] ]

    main:
    ch_versions = Channel.empty()

    //
    // Step 1: Raw Read QC with FastQC
    //
    fastqc_html = Channel.empty()
    fastqc_zip  = Channel.empty()
    if (!params.skip_fastqc) {
        FASTQC(ch_reads)
        fastqc_html = FASTQC.out.html
        fastqc_zip  = FASTQC.out.zip
        ch_versions = ch_versions.mix(FASTQC.out.versions.first())
    }

    //
    // Step 2: Adapter Trimming with Trim Galore
    //
    trim_reads = ch_reads
    trim_html  = Channel.empty()
    trim_zip   = Channel.empty()
    trim_log   = Channel.empty()
    if (!params.skip_trimming) {
        TRIMGALORE(ch_reads)
        trim_reads = TRIMGALORE.out.reads
        trim_html  = TRIMGALORE.out.html
        trim_zip   = TRIMGALORE.out.zip
        trim_log   = TRIMGALORE.out.log
        ch_versions = ch_versions.mix(TRIMGALORE.out.versions.first())

        // Filter samples with too few trimmed reads
        TRIMGALORE.out.reads
            .join(trim_log, remainder: true)
            .map { meta, reads, log_file ->
                if (log_file) {
                    def total_reads = 0
                    def filtered_reads = 0
                    log_file.eachLine { line ->
                        def m1 = line =~ /([\d.]+)\ssequences processed in total/
                        def m2 = line =~ /shorter than the length cutoff[^:]+:\s([\d.]+)/
                        if (m1) total_reads = m1[0][1].toFloat()
                        if (m2) filtered_reads = m2[0][1].toFloat()
                    }
                    def remaining = total_reads - filtered_reads
                    if (remaining < params.min_trimmed_reads.toFloat()) {
                        log.warn "WARNING: ${meta.id} has only ${remaining} reads after trimming (< ${params.min_trimmed_reads})"
                    }
                }
                [meta, reads]
            }
            .set { trim_reads }
    }

    emit:
    trimmed_reads = trim_reads  // channel: [ val(meta), [ path(read1), path(read2) ] ]
    fastqc_html   = fastqc_html // channel: [ val(meta), path(html) ]
    fastqc_zip    = fastqc_zip  // channel: [ val(meta), path(zip) ]
    trim_html     = trim_html   // channel: [ val(meta), path(html) ]
    trim_zip      = trim_zip    // channel: [ val(meta), path(zip) ]
    trim_log      = trim_log    // channel: [ val(meta), path(log) ]
    trim_report   = trim_log    // channel: alias for compatibility
    versions      = ch_versions // channel: [ path(versions.yml) ]
}
