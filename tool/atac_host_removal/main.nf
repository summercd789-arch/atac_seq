#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

//
// ATAC_HOST_REMOVAL: Alignment and Duplicate Marking
// Stages 3-4 in the ATAC-seq pipeline
//
// Standalone: nextflow run tool/atac_host_removal/main.nf --input "trimmed/*.fastq.gz" --fasta ref.fa -profile singularity
//

include { FASTQ_ALIGN_BOWTIE2  as ALIGN_BOWTIE2  } from '../../subworkflows/nf-core/fastq_align_bowtie2/main'
include { FASTQ_ALIGN_BWA      as ALIGN_BWA      } from '../../subworkflows/nf-core/fastq_align_bwa/main'
include { FASTQ_ALIGN_CHROMAP  as ALIGN_CHROMAP  } from '../../subworkflows/nf-core/fastq_align_chromap/main'
include { ALIGN_STAR                            } from '../../subworkflows/local/align_star'
include { BAM_MARKDUPLICATES_PICARD as MARKDUP_HOST } from '../../subworkflows/nf-core/bam_markduplicates_picard/main'

workflow ATAC_HOST_REMOVAL {
    take:
    ch_trimmed_reads   // channel: [ val(meta), [ path(read1), path(read2) ] ]
    ch_genome_fasta    // path: genome.fa
    aligner            // string: bwa | bowtie2 | chromap | star

    main:
    ch_versions = Channel.empty()
    ch_genome_bam        = Channel.empty()
    ch_genome_bam_index  = Channel.empty()
    ch_samtools_stats    = Channel.empty()
    ch_samtools_flagstat = Channel.empty()
    ch_samtools_idxstats = Channel.empty()

    ch_fasta = ch_genome_fasta
        ? Channel.value(file(ch_genome_fasta)).map { [ [:], it ] }
        : Channel.empty()

    if (aligner == 'bwa') {
        ch_bwa_index = params.bwa_index
            ? Channel.value([ [:], file(params.bwa_index) ])
            : Channel.empty()
        ALIGN_BWA(ch_trimmed_reads, ch_bwa_index, params.save_unaligned, ch_fasta)
        ch_genome_bam        = ALIGN_BWA.out.bam
        ch_genome_bam_index  = ALIGN_BWA.out.bai
        ch_samtools_stats    = ALIGN_BWA.out.stats
        ch_samtools_flagstat = ALIGN_BWA.out.flagstat
        ch_samtools_idxstats = ALIGN_BWA.out.idxstats
        ch_versions = ch_versions.mix(ALIGN_BWA.out.versions)
    } else if (aligner == 'bowtie2') {
        ch_bowtie2_index = params.bowtie2_index
            ? Channel.value([ [:], file(params.bowtie2_index) ])
            : Channel.empty()
        ALIGN_BOWTIE2(ch_trimmed_reads, ch_bowtie2_index, params.save_unaligned, false, ch_fasta)
        ch_genome_bam        = ALIGN_BOWTIE2.out.bam
        ch_genome_bam_index  = ALIGN_BOWTIE2.out.bai
        ch_samtools_stats    = ALIGN_BOWTIE2.out.stats
        ch_samtools_flagstat = ALIGN_BOWTIE2.out.flagstat
        ch_samtools_idxstats = ALIGN_BOWTIE2.out.idxstats
        ch_versions = ch_versions.mix(ALIGN_BOWTIE2.out.versions)
    } else if (aligner == 'chromap') {
        ch_chromap_index = params.chromap_index
            ? Channel.value([ [:], file(params.chromap_index) ])
            : Channel.empty()
        ALIGN_CHROMAP(ch_trimmed_reads, ch_chromap_index, ch_fasta, [], [], [], [])
        ch_genome_bam        = ALIGN_CHROMAP.out.bam
        ch_genome_bam_index  = ALIGN_CHROMAP.out.bai
        ch_samtools_stats    = ALIGN_CHROMAP.out.stats
        ch_samtools_flagstat = ALIGN_CHROMAP.out.flagstat
        ch_samtools_idxstats = ALIGN_CHROMAP.out.idxstats
        ch_versions = ch_versions.mix(ALIGN_CHROMAP.out.versions)
    } else if (aligner == 'star') {
        ch_star_index = params.star_index
            ? file(params.star_index)
            : Channel.empty()
        ALIGN_STAR(ch_trimmed_reads, ch_star_index, ch_fasta, params.seq_center ?: '')
        ch_genome_bam        = ALIGN_STAR.out.bam
        ch_genome_bam_index  = ALIGN_STAR.out.bai
        ch_samtools_stats    = ALIGN_STAR.out.stats
        ch_samtools_flagstat = ALIGN_STAR.out.flagstat
        ch_samtools_idxstats = ALIGN_STAR.out.idxstats
        ch_versions = ch_versions.mix(ALIGN_STAR.out.versions)
    }

    ch_fasta_val = ch_genome_fasta
        ? Channel.value(file(ch_genome_fasta)).map { [ [:], it ] }
        : Channel.empty()
    ch_fai_val = Channel.value([ [:], [] ])

    MARKDUP_HOST(
        ch_genome_bam.map { meta, bam ->
            def bam_file = bam instanceof List ? bam[0] : bam
            [meta, bam_file]
        },
        ch_fasta_val,
        ch_fai_val
    )
    ch_versions = ch_versions.mix(MARKDUP_HOST.out.versions)

    ch_samtools_flagstat
        .map { meta, flagstat ->
            def total = 0; def mapped = 0
            flagstat.eachLine { line ->
                if (line =~ /in total/) { total = (line =~ /(\d+)/)[0][1].toInteger() }
                if (line =~ /mapped/)   { mapped = (line =~ /(\d+)/)[0][1].toInteger() }
            }
            if (total > 0 && (mapped / total) < 0.5) {
                log.warn "WARNING: ${meta.id} alignment rate is < 50% (${String.format('%.1f', mapped/total*100)}%)"
            }
        }

    emit:
    filtered_bam       = MARKDUP_HOST.out.bam
    bai                = MARKDUP_HOST.out.bai
    markdup_bam        = MARKDUP_HOST.out.bam
    markdup_metrics    = MARKDUP_HOST.out.metrics
    flagstat           = MARKDUP_HOST.out.flagstat
    stats              = MARKDUP_HOST.out.stats
    idxstats           = MARKDUP_HOST.out.idxstats
    versions           = ch_versions
}

// ============================================================
// STANDALONE ENTRY — file-driven execution
// ============================================================
workflow {
    if (!params.input) {
        error "ERROR: --input is required. Provide trimmed FASTQ files or samplesheet."
    }
    if (!params.fasta) {
        error "ERROR: --fasta is required. Provide reference genome FASTA file path."
    }
    def aligner = params.aligner ?: 'bowtie2'
    if (!(aligner in ['bwa', 'bowtie2', 'chromap', 'star'])) {
        error "ERROR: --aligner must be one of: bwa, bowtie2, chromap, star. Got: ${aligner}"
    }

    // Validate reference fasta — single file path, never a glob
    def fasta_file = new File(params.fasta)
    if (!fasta_file.exists() || !fasta_file.isFile()) {
        error "ERROR: Reference FASTA not found: ${params.fasta}"
    }
    def fasta_name = fasta_file.getName().toLowerCase()
    if (!(fasta_name.endsWith('.fa') || fasta_name.endsWith('.fasta') || fasta_name.endsWith('.fa.gz'))) {
        error "ERROR: Reference FASTA must have .fa/.fasta/.fa.gz extension: ${fasta_file.getName()}"
    }

    // Build reads channel — detect CSV samplesheet vs FASTQ glob by extension
    // Note: params.input may be a glob pattern like "trimmed/*.fq.gz", so do NOT use
    // new File() or isFile() to test it. Use the parameter string extension directly.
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
    ATAC_HOST_REMOVAL(reads_ch, params.fasta, aligner)
}
