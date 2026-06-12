#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

//
// ATAC_DIFFERENTIAL: Peak Calling + Annotation + Consensus + Counting + Differential
//                    for Merged Replicates
// Stages 22-26 in the ATAC-seq pipeline
//
// Standalone: nextflow run tool/atac_differential/main.nf --peak_file peaks/*.narrowPeak --bam "samples/*.bam" --metadata metadata.tsv --group_column Group --control_group control --treatment_group treatment -profile singularity
//

include { BAM_PEAKS_CALL_QC_ANNOTATE_MACS2_HOMER as CALL_ANNOTATE_PEAKS_MERGED } from './subworkflows/local/bam_peaks_call_qc_annotate_macs2_homer'
include { BED_CONSENSUS_QUANTIFY_QC_BEDTOOLS_FEATURECOUNTS_DESEQ2 as CONSENSUS_QUANTIFY_QC_MERGED } from './subworkflows/local/bed_consensus_quantify_qc_bedtools_featurecounts_deseq2'

workflow ATAC_DIFFERENTIAL {
    take:
    ch_merged_bam         // channel: [ val(meta), path(bam), path(bai) ]
    ch_genome_annotation  // path: genome.gtf
    ch_blacklist          // path: blacklist.bed (optional)
    ch_samplesheet        // path: samplesheet.csv
    ch_comparison         // path: comparison.csv (optional)
    ch_peak_count_header      // path: multiqc header
    ch_frip_score_header      // path: multiqc header
    ch_peak_annotation_header // path: multiqc header
    ch_deseq2_pca_header      // path: multiqc header
    ch_deseq2_cluster_header  // path: multiqc header

    main:
    ch_versions = Channel.empty()

    ch_fasta_ch   = params.fasta ? Channel.value(file(params.fasta)) : Channel.empty()
    ch_gtf_ch     = params.gtf   ? Channel.value(file(params.gtf))   : Channel.empty()
    ch_macs_gsize = params.macs_gsize ?: 'hs'

    // peak_count_header, frip_score_header, peak_annotation_header — received via take:

    CALL_ANNOTATE_PEAKS_MERGED(
        ch_merged_bam.map { meta, bam, bai -> [ meta, bam, [] ] },
        ch_fasta_ch, ch_gtf_ch, ch_macs_gsize,
        '.mRp.clN_peaks.annotatePeaks.txt',
        ch_peak_count_header, ch_frip_score_header, ch_peak_annotation_header,
        params.narrow_peak, params.skip_peak_annotation, params.skip_peak_qc
    )
    ch_versions = ch_versions.mix(CALL_ANNOTATE_PEAKS_MERGED.out.versions)

    ch_consensus_bed     = Channel.empty()
    ch_consensus_saf     = Channel.empty()
    ch_counts             = Channel.empty()
    ch_counts_summary     = Channel.empty()
    ch_deseq2_pca_txt     = Channel.empty()
    ch_deseq2_cluster_txt = Channel.empty()
    ch_deseq2_qc_pdf      = Channel.empty()

    if (!params.skip_consensus_peaks) {
        // deseq2_pca_header, deseq2_cluster_header — received via take:
        ch_bams_for_consensus = ch_merged_bam.map { meta, bam, bai -> [ meta, bam ] }

        CONSENSUS_QUANTIFY_QC_MERGED(
            CALL_ANNOTATE_PEAKS_MERGED.out.peaks, ch_bams_for_consensus, ch_fasta_ch, ch_gtf_ch,
            ch_deseq2_pca_header, ch_deseq2_cluster_header,
            params.narrow_peak, params.skip_peak_annotation, params.skip_deseq2_qc
        )
        ch_consensus_bed     = CONSENSUS_QUANTIFY_QC_MERGED.out.consensus_bed
        ch_consensus_saf     = CONSENSUS_QUANTIFY_QC_MERGED.out.consensus_saf
        ch_counts             = CONSENSUS_QUANTIFY_QC_MERGED.out.featurecounts_txt
        ch_counts_summary     = CONSENSUS_QUANTIFY_QC_MERGED.out.featurecounts_summary
        ch_deseq2_pca_txt     = CONSENSUS_QUANTIFY_QC_MERGED.out.deseq2_qc_pca_multiqc
        ch_deseq2_cluster_txt = CONSENSUS_QUANTIFY_QC_MERGED.out.deseq2_qc_dists_multiqc
        ch_deseq2_qc_pdf      = CONSENSUS_QUANTIFY_QC_MERGED.out.deseq2_qc_pdf
        ch_versions = ch_versions.mix(CONSENSUS_QUANTIFY_QC_MERGED.out.versions)
    }

    CALL_ANNOTATE_PEAKS_MERGED.out.peaks
        .map { meta, peaks ->
            if (peaks.size() == 0) { log.error "ERROR: ${meta.id} (merged) has 0 peaks called!" }
            else if (peaks.size() < 100) { log.warn "WARNING: ${meta.id} (merged) has < 100 peaks (${peaks.size()})" }
        }

    emit:
    peaks              = CALL_ANNOTATE_PEAKS_MERGED.out.peaks
    peaks_xls          = CALL_ANNOTATE_PEAKS_MERGED.out.xls
    peaks_annotated    = CALL_ANNOTATE_PEAKS_MERGED.out.homer_annotatepeaks
    frip_multiqc       = CALL_ANNOTATE_PEAKS_MERGED.out.frip_multiqc
    peak_count_multiqc = CALL_ANNOTATE_PEAKS_MERGED.out.peak_count_multiqc
    consensus_peaks    = ch_consensus_bed
    consensus_saf      = ch_consensus_saf
    counts             = ch_counts
    counts_summary     = ch_counts_summary
    deseq2_pca         = ch_deseq2_pca_txt
    deseq2_cluster     = ch_deseq2_cluster_txt
    deseq2_qc_pdf      = ch_deseq2_qc_pdf
    versions           = ch_versions
}

// ============================================================
// STANDALONE ENTRY — file-driven execution
// ============================================================
workflow {
    if (!params.bam)            { error "ERROR: --bam is required. Provide sample-merged BAM files." }
    if (!params.metadata)       { error "ERROR: --metadata is required. Provide differential analysis metadata." }
    if (!params.group_column)   { error "ERROR: --group_column is required." }
    if (!params.control_group)  { error "ERROR: --control_group is required." }
    if (!params.treatment_group){ error "ERROR: --treatment_group is required." }
    if (!params.fasta)          { error "ERROR: --fasta is required for annotation." }
    if (!params.gtf)            { log.warn "WARNING: --gtf not provided; annotation will be skipped." }

    // Validate metadata
    def meta_file = file(params.metadata, checkIfExists: true)
    def header_line = meta_file.withReader { r -> r.readLine() }
    if (!header_line) { error "ERROR: Metadata file ${params.metadata} is empty" }
    def sep = header_line.contains('\t') ? '\t' : ','
    def headers = header_line.split(sep).collect { it.trim() }
    if (!headers.contains('sample')) { error "ERROR: Metadata missing column: sample" }
    if (!headers.contains(params.group_column)) {
        error "ERROR: Metadata missing group column '${params.group_column}'. Available: ${headers.join(', ')}"
    }

    // Parse metadata to get group values and validate control/treatment
    def groups = [] as Set
    meta_file.withReader { r ->
        r.readLine()
        r.eachLine { line ->
            def cols = line.split(sep)
            def gidx = headers.indexOf(params.group_column)
            if (gidx < cols.size()) { groups << cols[gidx].trim() }
        }
    }
    if (!groups.contains(params.control_group)) {
        error "ERROR: Control group '${params.control_group}' not found in metadata column '${params.group_column}'. Groups: ${groups.join(', ')}"
    }
    if (!groups.contains(params.treatment_group)) {
        error "ERROR: Treatment group '${params.treatment_group}' not found in metadata column '${params.group_column}'. Groups: ${groups.join(', ')}"
    }
    if (groups.size() < 2) {
        error "ERROR: Need at least 2 groups for differential analysis. Found: ${groups.size()}"
    }

    // Build BAM channel from glob — exclude *.bam.bai
    bam_ch = Channel.fromPath(params.bam, checkIfExists: true)
        .filter { bam_file ->
            bam_file.getName().endsWith('.bam') &&
            !bam_file.getName().endsWith('.bam.bai')
        }
        .map { bam_file ->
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
            def meta = [ id: bam_file.getBaseName() - ~/\.bam$/ ]
            tuple(meta, bam_file, bai_file)
        }

    bam_ch = bam_ch.ifEmpty {
        throw new IllegalArgumentException(
            "ERROR: No BAM files found from --bam ${params.bam}"
        )
    }

    def ch_gtf      = params.gtf ? Channel.value(file(params.gtf)) : Channel.empty()
    def ch_blacklist = Channel.empty()
    def ch_comparison = params.comparison ? Channel.value(file(params.comparison)) : Channel.empty()

    // Singleton reference files: Channel.value() broadcasts to all consumers
    def pipeline_root = baseDir
    def ch_peak_count_header    = Channel.value(file("${pipeline_root}/assets/multiqc/merged_replicate_peak_count_header.txt", checkIfExists: true))
    def ch_frip_score_header    = Channel.value(file("${pipeline_root}/assets/multiqc/merged_replicate_frip_score_header.txt", checkIfExists: true))
    def ch_peak_annotation_header = Channel.value(file("${pipeline_root}/assets/multiqc/merged_replicate_peak_annotation_header.txt", checkIfExists: true))
    def ch_deseq2_pca_header    = Channel.value(file("${pipeline_root}/assets/multiqc/merged_replicate_deseq2_pca_header.txt", checkIfExists: true))
    def ch_deseq2_cluster_header = Channel.value(file("${pipeline_root}/assets/multiqc/merged_replicate_deseq2_clustering_header.txt", checkIfExists: true))

    ATAC_DIFFERENTIAL(bam_ch, ch_gtf, ch_blacklist, Channel.empty(), ch_comparison,
        ch_peak_count_header, ch_frip_score_header, ch_peak_annotation_header,
        ch_deseq2_pca_header, ch_deseq2_cluster_header)
}
