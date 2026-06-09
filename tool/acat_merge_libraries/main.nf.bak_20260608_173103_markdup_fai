//
// ACAT_MERGE_LIBRARIES: Merge Libraries and Multi-step Filtering
// Stages 5-7k in the ATAC-seq pipeline
//
// Reference files: params.fasta resolved via --genome <key> from nextflow.config
//
// Composes: PICARD_MERGESAMFILES, PICARD_MARKDUPLICATES, BAM_FILTER_BAMTOOLS
//

// Dimension 5: as aliases — all repeated processes have unique names
include { PICARD_MERGESAMFILES as MERGE_LIB   } from '../../modules/nf-core/picard/mergesamfiles/main'
include { PICARD_MARKDUPLICATES as MARKDUP_LIB } from '../../modules/nf-core/picard/markduplicates/main'
include { SAMTOOLS_INDEX        as INDEX_LIB   } from '../../modules/nf-core/samtools/index/main'
include { SAMTOOLS_SORT         as SORT_LIB    } from '../../modules/nf-core/samtools/sort/main'
include { BAM_FILTER_BAMTOOLS   as FILTER_LIB  } from '../../subworkflows/local/bam_filter_bamtools'

workflow ACAT_MERGE_LIBRARIES {
    take:
    ch_markdup_bam    // channel: [ val(meta), path(bam), path(bai) ]
                       // meta must contain: id, single_end, sample_id, library
    ch_blacklist      // path: blacklist.bed (optional)
    mito_name         // string: mitochondrial chromosome name

    main:
    ch_versions = Channel.empty()

    //
    // Step 5: Merge Libraries (Picard MergeSamFiles)
    // Only merges when same sample_id has multiple libraries
    //
    ch_markdup_bam
        .map { meta, bam, bai ->
            def sample_key = meta.sample_id ?: meta.id
            [ sample_key, meta, bam, bai ]
        }
        .groupTuple(by: 0)
        .branch {
            single:  it[1].size() == 1
            multiple: it[1].size() > 1
        }
        .set { ch_grouped }

    // Single library: pass through directly
    ch_grouped.single
        .map { sample_key, metas, bams, bais ->
            [ metas[0], bams[0], bais[0] ]
        }
        .set { ch_single_lib }

    // Multiple libraries: merge
    ch_merged_lib = Channel.empty()
    ch_grouped.multiple
        .map { sample_key, metas, bams, bais ->
            def merged_meta = metas[0].clone()
            merged_meta.id = "${sample_key}_merged"
            [ merged_meta, bams ]
        }
        .set { ch_to_merge }

    if (!ch_to_merge.ifEmpty(false)) {
        MERGE_LIB(ch_to_merge)
        ch_merged_lib = MERGE_LIB.out.bam
            .join(MERGE_LIB.out.bai, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] }
        ch_versions = ch_versions.mix(MERGE_LIB.out.versions.first())
    }

    // Combine single + merged
    ch_all_libraries = ch_single_lib.mix(ch_merged_lib)

    //
    // Step 6: Re-mark Duplicates (Picard MarkDuplicates)
    //
    ch_remerged_bam = Channel.empty()
    ch_remerged_metrics = Channel.empty()
    ch_remerged_bai = Channel.empty()
    if (!ch_all_libraries.ifEmpty(false)) {
        // Fix: null-guard params.fasta to prevent file(null) crash
        ch_fasta_val = params.fasta ? Channel.value([ [:], file(params.fasta) ]) : Channel.empty()
        MARKDUP_LIB(
            ch_all_libraries.map { meta, bam, bai -> [meta, bam] },
            ch_fasta_val,
            Channel.empty()
        )
        ch_remerged_bam     = MARKDUP_LIB.out.bam
        ch_remerged_metrics = MARKDUP_LIB.out.metrics
        ch_versions = ch_versions.mix(MARKDUP_LIB.out.versions)

        // Index re-marked BAM
        INDEX_LIB(ch_remerged_bam)
        ch_remerged_bai = INDEX_LIB.out.bai
        ch_versions = ch_versions.mix(INDEX_LIB.out.versions)
    }

    //
    // Steps 7a-7k: Multi-step Filtering via BAM_FILTER_BAMTOOLS
    // This subworkflow handles:
    //   - mitochondrial read removal (via blacklist bed)
    //   - blacklist region filtering (via BEDTools intersect)
    //   - duplicate removal (via flag filter in BAMTools)
    //   - primary alignment filtering (via SAMtools flags)
    //   - multi-mapping removal (via MAPQ filter)
    //   - mismatch, softclip, insert size filtering (via BAMTools JSON)
    //   - orphan removal for PE data
    //   - discordant pair filtering (via pysam)
    //
    ch_filtered_bam     = Channel.empty()
    ch_filtered_bai     = Channel.empty()
    ch_filter_flagstat  = Channel.empty()
    ch_filter_stats     = Channel.empty()

    // Prepare filtered_bed from blacklist and mito_name
    ch_filter_bed = Channel.empty()
    if (ch_blacklist) {
        ch_filter_bed = Channel.value(file(ch_blacklist))
    }

    // Prepare BAMTools filter configs
    ch_bamtools_se_config = file(params.bamtools_filter_se_config)
    ch_bamtools_pe_config = file(params.bamtools_filter_pe_config)

    ch_bam_input = ch_remerged_bam.join(ch_remerged_bai, by: [0])

    if (!ch_bam_input.ifEmpty(false)) {
        // Fix: reuse null-guarded fasta channel
        FILTER_LIB(
            ch_bam_input,
            ch_filter_bed.ifEmpty([]),
            ch_fasta_val,
            Channel.value(ch_bamtools_se_config),
            Channel.value(ch_bamtools_pe_config)
        )
        ch_filtered_bam    = FILTER_LIB.out.bam
        ch_filtered_bai    = FILTER_LIB.out.bai
        ch_filter_flagstat = FILTER_LIB.out.flagstat
        ch_filter_stats    = FILTER_LIB.out.stats
        ch_versions = ch_versions.mix(FILTER_LIB.out.versions)
    }

    //
    // WARNING: Check filter rate
    //
    ch_filter_flagstat
        .map { meta, flagstat ->
            def remaining = 0
            flagstat.eachLine { line ->
                if (line =~ /in total/) {
                    remaining = (line =~ /(\d+)/)[0][1].toInteger()
                }
            }
            if (remaining == 0) {
                log.error "ERROR: ${meta.id} has 0 reads after filtering!"
            }
        }

    emit:
    merged_bam     = ch_all_libraries.map { meta, bam, bai -> [meta, bam] }     // channel: [ val(meta), path(bam) ]
    filtered_bam   = ch_filtered_bam                                             // channel: [ val(meta), path(bam) ]
    filtered_bai   = ch_filtered_bai                                             // channel: [ val(meta), path(bai) ]
    filter_stats   = ch_filter_stats                                             // channel: [ val(meta), path(stats) ]
    flagstat       = ch_filter_flagstat                                          // channel: [ val(meta), path(flagstat) ]
    versions       = ch_versions                                                 // channel: [ path(versions.yml) ]
}
