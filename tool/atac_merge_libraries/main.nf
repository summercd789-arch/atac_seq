#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

//
// ATAC_MERGE_LIBRARIES: Merge Libraries and Multi-step Filtering
// Stages 5-7k in the ATAC-seq pipeline
//
// Standalone: nextflow run tool/atac_merge_libraries/main.nf --bam "bam/*.bam" --metadata libraries.tsv -profile singularity
//

include { PICARD_MERGESAMFILES as MERGE_LIB   } from '../../modules/nf-core/picard/mergesamfiles/main'
include { PICARD_MARKDUPLICATES as MARKDUP_LIB } from '../../modules/nf-core/picard/markduplicates/main'
include { SAMTOOLS_INDEX        as INDEX_LIB   } from '../../modules/nf-core/samtools/index/main'
include { SAMTOOLS_SORT         as SORT_LIB    } from '../../modules/nf-core/samtools/sort/main'
include { BAM_FILTER_BAMTOOLS   as FILTER_LIB  } from '../../subworkflows/local/bam_filter_bamtools'

workflow ATAC_MERGE_LIBRARIES {
    take:
    ch_markdup_bam             // channel: [ val(meta), path(bam), path(bai) ]
    ch_blacklist               // channel: blacklist.bed (optional)
    mito_name                  // string: mitochondrial chromosome name
    ch_bamtools_filter_se      // path: bamtools_filter_se.json
    ch_bamtools_filter_pe      // path: bamtools_filter_pe.json
    ch_bampe_rm_orphan         // path: bampe_rm_orphan.py

    main:
    ch_versions = Channel.empty()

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

    ch_grouped.single
        .map { sample_key, metas, bams, bais -> [ metas[0], bams[0], bais[0] ] }
        .set { ch_single_lib }

    ch_merged_lib = Channel.empty()
    ch_grouped.multiple
        .map { sample_key, metas, bams, bais ->
            def merged_meta = metas[0].clone()
            merged_meta.id = "${sample_key}_merged"
            [ merged_meta, bams ]
        }
        .set { ch_to_merge }

    MERGE_LIB(ch_to_merge)
    ch_merged_lib = MERGE_LIB.out.bam.map { meta, bam -> [meta, bam, []] }
    ch_versions = ch_versions.mix(MERGE_LIB.out.versions.first())

    ch_all_libraries = ch_single_lib.mix(ch_merged_lib)

    ch_remerged_bam = Channel.empty()
    ch_remerged_metrics = Channel.empty()
    ch_remerged_bai = Channel.empty()
    // fasta is optional for merge_libraries; fallback to empty list so MARKDUP still triggers
    ch_fasta_val = params.fasta
        ? Channel.value([ [:], file(params.fasta, checkIfExists: true) ])
        : Channel.value([ [:], [] ])
    ch_fai_val = Channel.value([ [:], [] ])
    MARKDUP_LIB(
        ch_all_libraries.map { meta, bam, bai -> [meta, bam] },
        ch_fasta_val,
        ch_fai_val
    )
    ch_remerged_bam     = MARKDUP_LIB.out.bam
    ch_remerged_metrics = MARKDUP_LIB.out.metrics
    ch_versions = ch_versions.mix(MARKDUP_LIB.out.versions)

    INDEX_LIB(ch_remerged_bam)
    ch_remerged_bai = INDEX_LIB.out.bai
    ch_versions = ch_versions.mix(INDEX_LIB.out.versions)

    ch_filtered_bam     = Channel.empty()
    ch_filtered_bai     = Channel.empty()
    ch_filter_flagstat  = Channel.empty()
    ch_filter_stats     = Channel.empty()

    // ch_blacklist is a take channel (already a channel, NOT a file path).
    // Pass directly; ifEmpty handles the empty case inside FILTER_LIB.
    ch_filter_bed = ch_blacklist.ifEmpty([])

    ch_bam_input = ch_remerged_bam.join(ch_remerged_bai, by: [0])

    FILTER_LIB(
        ch_bam_input,
        ch_filter_bed,
        ch_fasta_val,
        ch_bamtools_filter_se,
        ch_bamtools_filter_pe,
        ch_bampe_rm_orphan
    )
    ch_filtered_bam    = FILTER_LIB.out.bam
    ch_filtered_bai    = FILTER_LIB.out.bai
    ch_filter_flagstat = FILTER_LIB.out.flagstat
    ch_filter_stats    = FILTER_LIB.out.stats
    ch_versions = ch_versions.mix(FILTER_LIB.out.versions)

    ch_filter_flagstat
        .map { meta, flagstat ->
            def remaining = 0
            flagstat.eachLine { line ->
                if (line =~ /in total/) { remaining = (line =~ /(\d+)/)[0][1].toInteger() }
            }
            if (remaining == 0) { log.error "ERROR: ${meta.id} has 0 reads after filtering!" }
        }

    emit:
    merged_bam     = ch_all_libraries.map { meta, bam, bai -> [meta, bam] }
    filtered_bam   = ch_filtered_bam
    filtered_bai   = ch_filtered_bai
    filter_stats   = ch_filter_stats
    flagstat       = ch_filter_flagstat
    versions       = ch_versions
}

// ============================================================
// STANDALONE ENTRY — file-driven execution
// ============================================================
workflow {
    if (!params.bam) { error "ERROR: --bam is required. Provide BAM files or glob pattern." }

    // Build BAM channel from glob — exclude *.bam.bai, only keep *.bam
    bam_ch = Channel.fromPath(params.bam, checkIfExists: true)
        .filter { bam_file ->
            bam_file.getName().endsWith('.bam') &&
            !bam_file.getName().endsWith('.bam.bai')
        }
        .map { bam_file ->
            // Auto-detect BAI: try sample.bam.bai first, then sample.bai
            def bai_path1 = bam_file.toString() + '.bai'
            def bai_path2 = bam_file.toString().replaceAll(/\.bam$/, '.bai')

            def bai_file = null
            if (file(bai_path1).exists()) { bai_file = file(bai_path1) }
            else if (file(bai_path2).exists()) { bai_file = file(bai_path2) }

            if (!bai_file) {
                throw new IllegalArgumentException(
                    "ERROR: BAM index not found for ${bam_file.getName()} " +
                    "(expected ${bai_path1} or ${bai_path2})"
                )
            }

            def sample_id = bam_file.getBaseName() - ~/\.bam$/
            def meta = [ id: sample_id, sample_id: sample_id ]
            tuple(meta, bam_file, bai_file)
        }

    bam_ch = bam_ch.ifEmpty {
        throw new IllegalArgumentException(
            "ERROR: No BAM files found from --bam ${params.bam}"
        )
    }

    // blacklist is optional — use fromPath for glob support, empty channel as fallback
    def ch_blacklist = params.blacklist
        ? Channel.fromPath(params.blacklist, checkIfExists: true)
        : Channel.empty()
    def mito_name = params.mito_name ?: 'chrM'

    // Build JSON config channels using baseDir to find project root
    // baseDir = tool/atac_merge_libraries → toRealPath → ../../ = project root
    def pipeline_root = file("${baseDir}/../..").toRealPath()
    def ch_bamtools_filter_se = Channel.fromPath(
        "${pipeline_root}/assets/bamtools_filter_se.json",
        checkIfExists: true
    )
    def ch_bamtools_filter_pe = Channel.fromPath(
        "${pipeline_root}/assets/bamtools_filter_pe.json",
        checkIfExists: true
    )
    def ch_bampe_rm_orphan = Channel.fromPath(
        "${pipeline_root}/bin/bampe_rm_orphan.py",
        checkIfExists: true
    )

    ATAC_MERGE_LIBRARIES(bam_ch, ch_blacklist, mito_name, ch_bamtools_filter_se, ch_bamtools_filter_pe, ch_bampe_rm_orphan)
}
