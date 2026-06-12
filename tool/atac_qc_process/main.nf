#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

//
// ATAC_QC_PROCESS: Raw Read QC and Adapter Trimming
// Stages 1-2 in the ATAC-seq pipeline
//
// Standalone: nextflow run tool/atac_qc_process/main.nf --input samplesheet.csv -profile singularity
//

include { FASTQC     as FASTQC_RAW     } from '../../modules/nf-core/fastqc/main'
include { FASTQC     as FASTQC_TRIMMED } from '../../modules/nf-core/fastqc/main'
include { TRIMGALORE                   } from '../../modules/nf-core/trimgalore/main'

workflow ATAC_QC_PROCESS {
    take:
    ch_reads          // channel: [ val(meta), [ path(read1), path(read2) ] ]

    main:
    ch_versions = Channel.empty()

    fastqc_html = Channel.empty()
    fastqc_zip  = Channel.empty()
    if (!params.skip_fastqc) {
        FASTQC_RAW(ch_reads)
        fastqc_html = FASTQC_RAW.out.html
        fastqc_zip  = FASTQC_RAW.out.zip
        ch_versions = ch_versions.mix(FASTQC_RAW.out.versions.first())
    }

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

        if (!params.skip_fastqc) {
            FASTQC_TRIMMED(trim_reads)
            trimmed_fastqc_html = FASTQC_TRIMMED.out.html
            trimmed_fastqc_zip  = FASTQC_TRIMMED.out.zip
            ch_versions = ch_versions.mix(FASTQC_TRIMMED.out.versions.first())
        }

        TRIMGALORE.out.reads
            .join(trim_log, remainder: true)
            .map { meta, reads, log_file ->
                if (log_file) {
                    def total_reads = 0
                    def filtered_reads = 0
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
    trimmed_reads       = trim_reads
    fastqc_raw_html     = fastqc_html
    fastqc_raw_zip      = fastqc_zip
    fastqc_trimmed_html = trimmed_fastqc_html
    fastqc_trimmed_zip  = trimmed_fastqc_zip
    trim_html           = trim_html
    trim_zip            = trim_zip
    trim_log            = trim_log
    versions            = ch_versions
}

// ============================================================
// STANDALONE ENTRY — file-driven execution
// ============================================================
workflow {
    if (!params.input) {
        error "ERROR: --input is required. Provide a samplesheet CSV or FASTQ glob pattern."
    }

    // Detect CSV vs FASTQ glob by parameter string extension.
    // Do NOT use file() / isFile() — params.input may be a glob like "trimmed/*.fq.gz".
    if (params.input.endsWith('.csv')) {
        reads_ch = Channel.fromPath(params.input, checkIfExists: true)
            .splitCsv(header: true)
            .map { row ->
                def meta = [
                    id: row.sample,
                    single_end: row.single_end ? row.single_end.toBoolean() : !row.fastq_2
                ]
                def reads = row.fastq_2
                    ? [ file(row.fastq_1, checkIfExists: true), file(row.fastq_2, checkIfExists: true) ]
                    : [ file(row.fastq_1, checkIfExists: true) ]
                [ meta, reads ]
            }
    } else {
        // FASTQ glob mode — fromFilePairs auto-detects paired-end pairs
        reads_ch = Channel.fromFilePairs(params.input, checkIfExists: true)
            .map { sample_id, reads ->
                def meta = [ id: sample_id, single_end: reads.size() == 1 ]
                [ meta, reads ]
            }
    }

    reads_ch = reads_ch.ifEmpty { error "ERROR: No input reads found from --input ${params.input}" }
    ATAC_QC_PROCESS(reads_ch)
}
