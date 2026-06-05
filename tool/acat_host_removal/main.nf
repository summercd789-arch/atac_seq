//
// ACAT_HOST_REMOVAL: Alignment and Duplicate Marking
// Stages 3-4 in the ATAC-seq pipeline
//
// Composes nf-core subworkflows for alignment (BWA/Bowtie2/Chromap/STAR)
// and Picard MarkDuplicates
//

// Alignment subworkflows (nf-core)
include { FASTQ_ALIGN_BOWTIE2  } from '../../../subworkflows/nf-core/fastq_align_bowtie2/main'
include { FASTQ_ALIGN_BWA      } from '../../../subworkflows/nf-core/fastq_align_bwa/main'
include { FASTQ_ALIGN_CHROMAP  } from '../../../subworkflows/nf-core/fastq_align_chromap/main'
include { ALIGN_STAR           } from '../align_star'

// Mark duplicates (nf-core)
include { BAM_MARKDUPLICATES_PICARD } from '../../../subworkflows/nf-core/bam_markduplicates_picard/main'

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

    // Prepare genome fasta channel
    ch_fasta = Channel.value(file(ch_genome_fasta))
        .map { [ [:], it ] }

    //
    // Step 3: Alignment based on selected aligner
    //
    if (aligner == 'bwa') {
        ch_bwa_index = file(params.bwa_index)
            ? Channel.value([ [:], file(params.bwa_index) ])
            : Channel.empty()
        FASTQ_ALIGN_BWA(
            ch_trimmed_reads,
            ch_bwa_index,
            params.save_unaligned,
            ch_fasta
        )
        ch_genome_bam        = FASTQ_ALIGN_BWA.out.bam
        ch_genome_bam_index  = FASTQ_ALIGN_BWA.out.bai
        ch_samtools_stats    = FASTQ_ALIGN_BWA.out.stats
        ch_samtools_flagstat = FASTQ_ALIGN_BWA.out.flagstat
        ch_samtools_idxstats = FASTQ_ALIGN_BWA.out.idxstats
        ch_versions = ch_versions.mix(FASTQ_ALIGN_BWA.out.versions)
    } else if (aligner == 'bowtie2') {
        ch_bowtie2_index = file(params.bowtie2_index)
            ? Channel.value([ [:], file(params.bowtie2_index) ])
            : Channel.empty()
        FASTQ_ALIGN_BOWTIE2(
            ch_trimmed_reads,
            ch_bowtie2_index,
            params.save_unaligned,
            false,
            ch_fasta
        )
        ch_genome_bam        = FASTQ_ALIGN_BOWTIE2.out.bam
        ch_genome_bam_index  = FASTQ_ALIGN_BOWTIE2.out.bai
        ch_samtools_stats    = FASTQ_ALIGN_BOWTIE2.out.stats
        ch_samtools_flagstat = FASTQ_ALIGN_BOWTIE2.out.flagstat
        ch_samtools_idxstats = FASTQ_ALIGN_BOWTIE2.out.idxstats
        ch_versions = ch_versions.mix(FASTQ_ALIGN_BOWTIE2.out.versions)
    } else if (aligner == 'chromap') {
        ch_chromap_index = file(params.chromap_index)
            ? Channel.value([ [:], file(params.chromap_index) ])
            : Channel.empty()
        FASTQ_ALIGN_CHROMAP(
            ch_trimmed_reads,
            ch_chromap_index,
            ch_fasta,
            [], [], [], []
        )
        ch_genome_bam        = FASTQ_ALIGN_CHROMAP.out.bam
        ch_genome_bam_index  = FASTQ_ALIGN_CHROMAP.out.bai
        ch_samtools_stats    = FASTQ_ALIGN_CHROMAP.out.stats
        ch_samtools_flagstat = FASTQ_ALIGN_CHROMAP.out.flagstat
        ch_samtools_idxstats = FASTQ_ALIGN_CHROMAP.out.idxstats
        ch_versions = ch_versions.mix(FASTQ_ALIGN_CHROMAP.out.versions)
    } else if (aligner == 'star') {
        ch_star_index = file(params.star_index)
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
    ch_fasta_val = Channel.value(file(ch_genome_fasta)).map { [ [:], it ] }
    ch_fai_val   = Channel.empty()  // fai will be auto-detected by Picard

    BAM_MARKDUPLICATES_PICARD(
        ch_genome_bam.map { meta, bam -> [meta, bam[0]] },
        ch_fasta_val,
        ch_fai_val
    )
    ch_versions = ch_versions.mix(BAM_MARKDUPLICATES_PICARD.out.versions)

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
    bam_sorted       = ch_genome_bam                                                     // channel: [ val(meta), path(bam) ]
    bai              = ch_genome_bam_index                                               // channel: [ val(meta), path(bai) ]
    markdup_bam      = BAM_MARKDUPLICATES_PICARD.out.bam                                 // channel: [ val(meta), path(bam) ]
    markdup_metrics  = BAM_MARKDUPLICATES_PICARD.out.metrics                             // channel: [ val(meta), path(metrics) ]
    flagstat         = BAM_MARKDUPLICATES_PICARD.out.flagstat                            // channel: [ val(meta), path(flagstat) ]
    stats            = BAM_MARKDUPLICATES_PICARD.out.stats                               // channel: [ val(meta), path(stats) ]
    idxstats         = BAM_MARKDUPLICATES_PICARD.out.idxstats                            // channel: [ val(meta), path(idxstats) ]
    versions         = ch_versions                                                       // channel: [ path(versions.yml) ]
}
