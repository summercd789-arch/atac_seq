#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

//
// ATAC_MERGE_SAMPLES: Merge Replicates, Re-mark Duplicates, Remove Dups, bigWig
// Stages 18-21 in the ATAC-seq pipeline
//
// Standalone: nextflow run tool/atac_merge_samples/main.nf --bam "merged/*.bam" --metadata metadata.tsv --group_column Group -profile singularity
//

include { PICARD_MERGESAMFILES as MERGE_SAM    } from '../../modules/nf-core/picard/mergesamfiles/main'
include { PICARD_MARKDUPLICATES as MARKDUP_SAM  } from '../../modules/nf-core/picard/markduplicates/main'
include { SAMTOOLS_INDEX        as INDEX_SAM    } from '../../modules/nf-core/samtools/index/main'
include { SAMTOOLS_SORT         as SORT_SAM     } from '../../modules/nf-core/samtools/sort/main'
include { BAM_SORT_STATS_SAMTOOLS as SORTSTATS_SAM } from '../../subworkflows/nf-core/bam_sort_stats_samtools/main'
include { BAM_BEDGRAPH_BIGWIG_BEDTOOLS_UCSC as BAM2BW_SAM } from '../../subworkflows/local/bam_bedgraph_bigwig_bedtools_ucsc'

workflow ATAC_MERGE_SAMPLES {
    take:
    ch_filtered_bam    // channel: [ val(meta), path(bam), path(bai) ]
    ch_samplesheet     // path: samplesheet.csv

    main:
    ch_versions = Channel.empty()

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

    ch_grouped.single
        .map { group, metas, bams, bais ->
            log.info "INFO: Single replicate for group '${group}', skipping merge"
            [ metas[0], bams[0] ]
        }
        .set { ch_single_rep }

    ch_merged_rep = Channel.empty()
    ch_grouped.multiple
        .map { group, metas, bams, bais ->
            def merged_meta = [ id: "${group}_merged", group: group, replicate_count: metas.size() ]
            [ merged_meta, bams ]
        }
        .set { ch_to_merge }

    MERGE_SAM(ch_to_merge)
    ch_merged_rep = MERGE_SAM.out.bam
    ch_versions = ch_versions.mix(MERGE_SAM.out.versions.first())

    ch_all_replicates = ch_single_rep.mix(ch_merged_rep)

    // fasta is optional for merge_samples; fallback to empty list so MARKDUP still triggers
    ch_fasta_val = params.fasta
        ? Channel.value([ [:], file(params.fasta, checkIfExists: true) ])
        : Channel.value([ [:], [] ])
    ch_fai_val = Channel.value([ [:], [] ])
    MARKDUP_SAM(ch_all_replicates, ch_fasta_val, ch_fai_val)
    ch_versions = ch_versions.mix(MARKDUP_SAM.out.versions)

    INDEX_SAM(MARKDUP_SAM.out.bam)
    ch_versions = ch_versions.mix(INDEX_SAM.out.versions)

    ch_dedup_bam = Channel.empty()
    ch_dedup_bai = Channel.empty()
    ch_dedup_flagstat = Channel.empty()

    SORT_SAM(MARKDUP_SAM.out.bam)
    ch_versions = ch_versions.mix(SORT_SAM.out.versions.first())

    SORTSTATS_SAM(SORT_SAM.out.bam, ch_fasta_val)
    ch_dedup_bam      = SORTSTATS_SAM.out.bam
    ch_dedup_bai      = SORTSTATS_SAM.out.bai
    ch_dedup_flagstat = SORTSTATS_SAM.out.flagstat
    ch_versions = ch_versions.mix(SORTSTATS_SAM.out.versions)

    ch_merged_bigwig = Channel.empty()
    if (!params.skip_plot_profile) {
        ch_dedup_flagstat_joined = ch_dedup_bam
            .join(ch_dedup_flagstat, by: [0])
            .map { meta, bam, flagstat -> [ meta, bam, flagstat ] }
        BAM2BW_SAM(ch_dedup_flagstat_joined, Channel.empty())
        ch_merged_bigwig = BAM2BW_SAM.out.bigwig
        ch_versions = ch_versions.mix(BAM2BW_SAM.out.versions)
    }

    ch_dedup_flagstat
        .map { meta, flagstat ->
            def total = 0
            flagstat.eachLine { line ->
                if (line =~ /in total/) { total = (line =~ /(\d+)/)[0][1].toInteger() }
            }
            if (total < 10000) { log.warn "WARNING: ${meta.id} has < 10,000 reads after dedup (${total})" }
        }

    emit:
    merged_bam     = ch_all_replicates
    markdup_bam    = MARKDUP_SAM.out.bam
    markdup_metrics = MARKDUP_SAM.out.metrics
    dedup_bam      = ch_dedup_bam
    dedup_bai      = ch_dedup_bai
    flagstat       = ch_dedup_flagstat
    bigwig         = ch_merged_bigwig
    versions       = ch_versions
}

// ============================================================
// STANDALONE ENTRY — file-driven execution
// ============================================================
workflow {
    if (!params.bam)      { error "ERROR: --bam is required. Provide sample-level BAM files or glob." }
    if (!params.metadata) { error "ERROR: --metadata is required. Provide group metadata TSV/CSV." }
    if (!params.group_column) { error "ERROR: --group_column is required. Specify the metadata column for grouping." }

    // Validate metadata exists and parse header
    def meta_file = file(params.metadata, checkIfExists: true)
    def header_line = meta_file.withReader { r -> r.readLine() }
    if (!header_line) { error "ERROR: Metadata file ${params.metadata} is empty" }
    def sep = header_line.contains('\t') ? '\t' : ','
    def headers = header_line.split(sep).collect { it.trim() }
    if (!headers.contains('sample')) { error "ERROR: Metadata missing required column: sample" }
    if (!headers.contains(params.group_column)) {
        error "ERROR: Metadata missing group column '${params.group_column}'. Available columns: ${headers.join(', ')}"
    }

    // Parse metadata to get sample→group mapping
    def sample_groups = [:]
    meta_file.withReader { r ->
        r.readLine()  // skip header
        r.eachLine { line ->
            def cols = line.split(sep)
            if (cols.size() >= 2) {
                def sample = cols[0].trim()
                def group_idx = headers.indexOf(params.group_column)
                if (group_idx < cols.size()) {
                    sample_groups[sample] = cols[group_idx].trim()
                }
            }
        }
    }

    // Build [meta, bam, bai] channel from BAM glob — exclude *.bam.bai
    bam_ch = Channel.fromPath(params.bam, checkIfExists: true)
        .filter { bam_file ->
            bam_file.getName().endsWith('.bam') &&
            !bam_file.getName().endsWith('.bam.bai')
        }
        .map { bam_file ->
            def sample_id = bam_file.getBaseName() - ~/\.bam$/
            def bai1 = file(bam_file.toString() + '.bai')
            def bai2 = file(bam_file.toString().replaceAll(/\.bam$/, '.bai'))
            def bai_file = null
            if (bai1.exists()) { bai_file = bai1 }
            else if (bai2.exists()) { bai_file = bai2 }

            if (!bai_file) {
                throw new IllegalArgumentException(
                    "ERROR: BAI index not found for ${bam_file.getName()}"
                )
            }

            def group = sample_groups[sample_id] ?: sample_id
            def meta = [ id: sample_id, group: group ]
            tuple(meta, bam_file, bai_file)
        }

    bam_ch = bam_ch.ifEmpty {
        throw new IllegalArgumentException(
            "ERROR: No BAM files found from --bam ${params.bam}"
        )
    }

    ATAC_MERGE_SAMPLES(bam_ch, Channel.empty())
}
