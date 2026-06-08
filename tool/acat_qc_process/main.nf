//
// ACAT_QC_PROCESS: Raw Read QC and Adapter Trimming
// Stages 1-2 in the ATAC-seq pipeline
//
// Reference files: resolved dynamically via --genome <key> from nextflow.config
//
// Composes nf-core modules: FASTQC (raw + trimmed) + TRIMGALORE
//

// Dimension 5: as aliases — FASTQC called twice (raw + trimmed)
include { FASTQC     as FASTQC_RAW     } from '../../modules/nf-core/fastqc/main'
include { FASTQC     as FASTQC_TRIMMED } from '../../modules/nf-core/fastqc/main'
include { TRIMGALORE                   } from '../../modules/nf-core/trimgalore/main'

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
        FASTQC_RAW(ch_reads)
        fastqc_html = FASTQC_RAW.out.html
        fastqc_zip  = FASTQC_RAW.out.zip
        ch_versions = ch_versions.mix(FASTQC_RAW.out.versions.first())
    }

    //
    // Step 2: Adapter Trimming with Trim Galore
    //
    trim_reads = ch_reads
    trim_html  = Channel.empty()
    trim_zip   = Channel.empty()
    trim_log   = Channel.empty()
    trimmed_fastqc_html = Channel.empty()
    trimmed_fastqc_zip  = Channel.empty()
    if (!params.skip_trimming) {
        TRIMGALORE(ch_reads)
        trim_reads = TRIMGALORE.out.reads
        trim_html  = TRIMGALORE.out.html
        trim_zip   = TRIMGALORE.out.zip
        trim_log   = TRIMGALORE.out.log
        ch_versions = ch_versions.mix(TRIMGALORE.out.versions.first())

        // Dimension 1: FASTQC on trimmed reads (per doc Module1 internal processes)
        if (!params.skip_fastqc) {
            FASTQC_TRIMMED(trim_reads)
            trimmed_fastqc_html = FASTQC_TRIMMED.out.html
            trimmed_fastqc_zip  = FASTQC_TRIMMED.out.zip
            ch_versions = ch_versions.mix(FASTQC_TRIMMED.out.versions.first())
        }

        // Filter samples with too few trimmed reads
        TRIMGALORE.out.reads
            .join(trim_log, remainder: true)
            .map { meta, reads, log_file ->
                if (log_file) {
                    def total_reads = 0
                    def filtered_reads = 0
                    // Fix: .join() wraps log_file in ArrayList[file1,file2,...]
                    // Use [-1] for PE (last=R2 log has totals), [0] for SE
                    def log = meta.single_end ? log_file[0] : log_file[-1]
                    log.eachLine { line ->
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
    trimmed_reads       = trim_reads            // channel: [ val(meta), [ path(r1), path(r2) ] ]
    fastqc_raw_html     = fastqc_html           // channel: [ val(meta), path(html) ]
    fastqc_raw_zip      = fastqc_zip            // channel: [ val(meta), path(zip) ]
    fastqc_trimmed_html = trimmed_fastqc_html   // channel: [ val(meta), path(html) ]
    fastqc_trimmed_zip  = trimmed_fastqc_zip    // channel: [ val(meta), path(zip) ]
    trim_html           = trim_html             // channel: [ val(meta), path(html) ]
    trim_zip            = trim_zip              // channel: [ val(meta), path(zip) ]
    trim_log            = trim_log              // channel: [ val(meta), path(log) ]
    versions            = ch_versions           // channel: [ path(versions.yml) ]
}
