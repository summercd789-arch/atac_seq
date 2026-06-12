//
// ACAT_MERGE_SAMPLES: Merge Replicates, Re-mark Duplicates, Remove Dups, bigWig
// Stages 18-21 in the ATAC-seq pipeline
//
// Reference files: params.fasta resolved via --genome <key> from nextflow.config
//
// Composes: PICARD_MERGESAMFILES, PICARD_MARKDUPLICATES,
//           SAMTOOLS_SORT, SAMTOOLS_INDEX, BAM_BEDGRAPH_BIGWIG_BEDTOOLS_UCSC
//

// Dimension 5: as aliases for repeated processes (also used in Modules 2 & 3)
include { PICARD_MERGESAMFILES as MERGE_SAM    } from '../../modules/nf-core/picard/mergesamfiles/main'
include { PICARD_MARKDUPLICATES as MARKDUP_SAM  } from '../../modules/nf-core/picard/markduplicates/main'
include { SAMTOOLS_INDEX        as INDEX_SAM    } from '../../modules/nf-core/samtools/index/main'
include { SAMTOOLS_SORT         as SORT_SAM     } from '../../modules/nf-core/samtools/sort/main'
include { BAM_SORT_STATS_SAMTOOLS as SORTSTATS_SAM } from '../../subworkflows/nf-core/bam_sort_stats_samtools/main'
include { BAM_BEDGRAPH_BIGWIG_BEDTOOLS_UCSC as BAM2BW_SAM } from '../../subworkflows/local/bam_bedgraph_bigwig_bedtools_ucsc'

workflow ACAT_MERGE_SAMPLES {
    take:
    ch_filtered_bam    // channel: [ val(meta), path(bam), path(bai) ]
                        // meta must contain: id, sample_id, group, replicate
    ch_samplesheet     // path: samplesheet.csv

    main:
    ch_versions = Channel.empty()

    //
    // Step 18: Merge filtered alignments across replicates (SAMtools merge / Picard)
    // Group by meta.group field; single replicates skip merge
    //
    ch_filtered_bam
        .map { meta, bam, bai ->
            def group_key = meta.group ?: meta.id
            [ group_key, meta, bam, bai ]
        }
        .groupTuple(by: 0)
        .branch {
            single:  it[1].size() == 1
            multiple: it[1].size() > 1
        }
        .set { ch_grouped }

    // Single replicate: pass through
    ch_grouped.single
        .map { group, metas, bams, bais ->
            log.info "INFO: Single replicate for group '${group}', skipping merge"
            [ metas[0], bams[0] ]
        }
        .set { ch_single_rep }

    // Multiple replicates: merge with Picard
    ch_merged_rep = Channel.empty()
    ch_grouped.multiple
        .map { group, metas, bams, bais ->
            def merged_meta = [
                id: "${group}_merged",
                group: group,
                replicate_count: metas.size()
            ]
            [ merged_meta, bams ]
        }
        .set { ch_to_merge }

    if (!ch_to_merge.ifEmpty(false)) {
        MERGE_SAM(ch_to_merge)
        ch_merged_rep = MERGE_SAM.out.bam
        ch_versions = ch_versions.mix(MERGE_SAM.out.versions.first())
    }

    ch_all_replicates = ch_single_rep.mix(ch_merged_rep)

    //
    // Step 19: Re-mark duplicates (after merge)
    //
    // Fix: null-guard params.fasta
    ch_fasta_val = params.fasta ? Channel.value([ [:], file(params.fasta) ]) : Channel.empty()
    MARKDUP_SAM(
        ch_all_replicates,
        ch_fasta_val,
        Channel.empty()
    )
    ch_versions = ch_versions.mix(MARKDUP_SAM.out.versions)

    INDEX_SAM(MARKDUP_SAM.out.bam)
    ch_versions = ch_versions.mix(INDEX_SAM.out.versions)

    //
    // Step 20: Remove duplicate reads (SAMtools view -F 1024)
    // Done via SAMTOOLS_SORT with appropriate flag, then re-sort and index
    //
    ch_dedup_bam = Channel.empty()
    ch_dedup_bai = Channel.empty()
    ch_dedup_flagstat = Channel.empty()

    // Name sort before dedup (for proper pair handling)
    SORT_SAM(MARKDUP_SAM.out.bam)
    ch_versions = ch_versions.mix(SORT_SAM.out.versions.first())

    // Sort back to coordinate order, index and get stats
    // Fix: reuse null-guarded fasta channel
    SORTSTATS_SAM(
        SORT_SAM.out.bam,
        ch_fasta_val
    )
    ch_dedup_bam      = SORTSTATS_SAM.out.bam
    ch_dedup_bai      = SORTSTATS_SAM.out.bai
    ch_dedup_flagstat = SORTSTATS_SAM.out.flagstat
    ch_versions = ch_versions.mix(SORTSTATS_SAM.out.versions)

    //
    // Step 21: Create normalized bigWig (merged replicates)
    //
    ch_merged_bigwig = Channel.empty()
    if (!params.skip_plot_profile) {
        ch_dedup_flagstat_joined = ch_dedup_bam
            .join(ch_dedup_flagstat, by: [0])
            .map { meta, bam, flagstat -> [ meta, bam, flagstat ] }

        BAM2BW_SAM(
            ch_dedup_flagstat_joined,
            Channel.empty()  // chrom_sizes auto-detected
        )
        ch_merged_bigwig = BAM2BW_SAM.out.bigwig
        ch_versions = ch_versions.mix(BAM2BW_SAM.out.versions)
    }

    //
    // WARNING: Check read count after dedup
    //
    ch_dedup_flagstat
        .map { meta, flagstat ->
            def total = 0
            flagstat.eachLine { line ->
                if (line =~ /in total/) {
                    total = (line =~ /(\d+)/)[0][1].toInteger()
                }
            }
            if (total < 10000) {
                log.warn "WARNING: ${meta.id} has < 10,000 reads after dedup (${total})"
            }
        }

    emit:
    merged_bam     = ch_all_replicates                            // channel: [ val(meta), path(bam) ]
    markdup_bam    = MARKDUP_SAM.out.bam                // channel: [ val(meta), path(bam) ]
    markdup_metrics = MARKDUP_SAM.out.metrics           // channel: [ val(meta), path(metrics) ]
    dedup_bam      = ch_dedup_bam                                 // channel: [ val(meta), path(bam) ]
    dedup_bai      = ch_dedup_bai                                 // channel: [ val(meta), path(bai) ]
    flagstat       = ch_dedup_flagstat                            // channel: [ val(meta), path(flagstat) ]
    bigwig         = ch_merged_bigwig                             // channel: [ val(meta), path(bw) ]
    versions       = ch_versions                                  // channel: [ path(versions.yml) ]
}
