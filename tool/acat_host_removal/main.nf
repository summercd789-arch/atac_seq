//
// ACAT_HOST_REMOVAL: Alignment and Duplicate Marking
// Stages 3-4 in the ATAC-seq pipeline
//
// Reference files: params.fasta resolved via --genome <key> from nextflow.config
// Indices: built internally by aligner processes (no pre-built index paths)
//
// Composes nf-core subworkflows for alignment (BWA/Bowtie2/Chromap/STAR)
// and Picard MarkDuplicates
//

// Dimension 5: as aliases for alignment subworkflows
include { FASTQ_ALIGN_BOWTIE2  as ALIGN_BOWTIE2  } from '../../subworkflows/nf-core/fastq_align_bowtie2/main'
include { FASTQ_ALIGN_BWA      as ALIGN_BWA      } from '../../subworkflows/nf-core/fastq_align_bwa/main'
include { FASTQ_ALIGN_CHROMAP  as ALIGN_CHROMAP  } from '../../subworkflows/nf-core/fastq_align_chromap/main'
include { ALIGN_STAR                            } from '../../subworkflows/local/align_star'

// Mark duplicates (nf-core) — Dimension 5: unique alias for multi-module usage
include { BAM_MARKDUPLICATES_PICARD as MARKDUP_HOST } from '../../subworkflows/nf-core/bam_markduplicates_picard/main'

workflow ACAT_HOST_REMOVAL {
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

    // Fix: null-guard — wrap genome fasta only if non-null
    ch_fasta = ch_genome_fasta
        ? Channel.value(file(ch_genome_fasta)).map { [ [:], it ] }
        : Channel.empty()

    //
    // Step 3: Alignment based on selected aligner
    //
    if (aligner == 'bwa') {
        // Fix: use params value as boolean instead of file() to avoid file(null) crash
        ch_bwa_index = params.bwa_index
            ? Channel.value([ [:], file(params.bwa_index) ])
            : Channel.empty()
        ALIGN_BWA(
            ch_trimmed_reads,
            ch_bwa_index,
            params.save_unaligned,
            ch_fasta
        )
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
        ALIGN_BOWTIE2(
            ch_trimmed_reads,
            ch_bowtie2_index,
            params.save_unaligned,
            false,
            ch_fasta
        )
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
        ALIGN_CHROMAP(
            ch_trimmed_reads,
            ch_chromap_index,
            ch_fasta,
            [], [], [], []
        )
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
        ALIGN_STAR(
            ch_trimmed_reads,
            ch_star_index,
            ch_fasta,
            params.seq_center ?: ''
        )
        ch_genome_bam        = ALIGN_STAR.out.bam
        ch_genome_bam_index  = ALIGN_STAR.out.bai
        ch_samtools_stats    = ALIGN_STAR.out.stats
        ch_samtools_flagstat = ALIGN_STAR.out.flagstat
        ch_samtools_idxstats = ALIGN_STAR.out.idxstats
        ch_versions = ch_versions.mix(ALIGN_STAR.out.versions)
    }

    //
    // Step 4: Mark Duplicates with Picard
    //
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

    //
    // WARNING: Check alignment rate
    //
    ch_samtools_flagstat
        .map { meta, flagstat ->
            def total = 0
            def mapped = 0
            flagstat.eachLine { line ->
                if (line =~ /in total/) {
                    total = (line =~ /(\d+)/)[0][1].toInteger()
                }
                if (line =~ /mapped/) {
                    mapped = (line =~ /(\d+)/)[0][1].toInteger()
                }
            }
            if (total > 0 && (mapped / total) < 0.5) {
                log.warn "WARNING: ${meta.id} alignment rate is < 50% (${String.format('%.1f', mapped/total*100)}%)"
            }
        }

    emit:
    filtered_bam       = MARKDUP_HOST.out.bam          // channel: [ val(meta), path(bam) ] — matches workflow-definition.json
    bai                = MARKDUP_HOST.out.bai          // channel: [ val(meta), path(bai) ]
    markdup_bam        = MARKDUP_HOST.out.bam          // channel: [ val(meta), path(bam) ]
    markdup_metrics    = MARKDUP_HOST.out.metrics      // channel: [ val(meta), path(metrics) ]
    flagstat           = MARKDUP_HOST.out.flagstat     // channel: [ val(meta), path(flagstat) ]
    stats              = MARKDUP_HOST.out.stats        // channel: [ val(meta), path(stats) ]
    idxstats           = MARKDUP_HOST.out.idxstats     // channel: [ val(meta), path(idxstats) ]
    versions           = ch_versions                   // channel: [ path(versions.yml) ]
}
