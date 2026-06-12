#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

//
// ATAC_COMPLEXITY_QC: Complexity QC, bigWig, Peak Calling, Annotation,
//                     Consensus Peaks, Differential Accessibility, ATAC QC Report
// Stages 8-17 in the ATAC-seq pipeline
//
// Standalone: nextflow run tool/atac_complexityqc/main.nf --bam "merged/*.bam" --genome hg38 -profile singularity
//

include { PICARD_COLLECTMULTIPLEMETRICS as PICARD_COLLECTMULTIPLEMETRICS_LIB } from './modules/nf-core/picard/collectmultiplemetrics/main'
include { PRESEQ_LCEXTRAP               as PRESEQ_LCEXTRAP_LIB               } from './modules/nf-core/preseq/lcextrap/main'
include { BAM_BEDGRAPH_BIGWIG_BEDTOOLS_UCSC as BAM_TO_BIGWIG } from './subworkflows/local/bam_bedgraph_bigwig_bedtools_ucsc'
include { BIGWIG_PLOT_DEEPTOOLS as DEEPTOOLS_PLOTS } from './subworkflows/local/bigwig_plot_deeptools'
include { BAM_PEAKS_CALL_QC_ANNOTATE_MACS2_HOMER as CALL_ANNOTATE_PEAKS } from './subworkflows/local/bam_peaks_call_qc_annotate_macs2_homer'
include { BED_CONSENSUS_QUANTIFY_QC_BEDTOOLS_FEATURECOUNTS_DESEQ2 as CONSENSUS_QUANTIFY_QC } from './subworkflows/local/bed_consensus_quantify_qc_bedtools_featurecounts_deseq2'
include { ATAQV_ATAQV as ATAQV_ATAQV_LIB } from './modules/nf-core/ataqv/ataqv/main'
include { ATAQV_MKARV as ATAQV_MKARV_LIB } from './modules/nf-core/ataqv/mkarv/main'
include { DEEPTOOLS_PLOTFINGERPRINT as DEEPTOOLS_PLOTFINGERPRINT_LIB } from './modules/nf-core/deeptools/plotfingerprint/main'

workflow ATAC_COMPLEXITY_QC {
    take:
    ch_filtered_bam       // channel: [ val(meta), path(bam), path(bai), path(flagstat) ]
    ch_gene_bed           // path: genes.bed
    ch_genome_annotation  // path: genome.gtf
    ch_blacklist          // path: blacklist.bed (optional)
    ch_samplesheet        // path: samplesheet.csv
    ch_peak_count_header      // path: multiqc header
    ch_frip_score_header      // path: multiqc header
    ch_peak_annotation_header // path: multiqc header
    ch_deseq2_pca_header      // path: multiqc header
    ch_deseq2_cluster_header  // path: multiqc header
    ch_autosomes              // path: autosomes.txt
    ch_chrom_sizes            // path: chrom.sizes

    main:
    ch_versions = Channel.empty()

    ch_bam_only = ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam ] }
    ch_bam_flagstat = ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam, flagstat ] }

    ch_complexity_metrics = Channel.empty()
    ch_preseq_curve       = Channel.empty()

    if (!params.skip_picard_metrics && params.fasta) {
        PICARD_COLLECTMULTIPLEMETRICS_LIB(
            ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam, [] ] },
            Channel.value([ [:], file(params.fasta) ]),
            Channel.empty()
        )
        ch_complexity_metrics = PICARD_COLLECTMULTIPLEMETRICS_LIB.out.metrics
        ch_versions = ch_versions.mix(PICARD_COLLECTMULTIPLEMETRICS_LIB.out.versions.first())
    }

    if (!params.skip_preseq) {
        PRESEQ_LCEXTRAP_LIB(ch_bam_only)
        ch_preseq_curve = PRESEQ_LCEXTRAP_LIB.out.lc_extrap
        ch_versions = ch_versions.mix(PRESEQ_LCEXTRAP_LIB.out.versions.first())
    }

    ch_bigwig     = Channel.empty()
    ch_bedgraph   = Channel.empty()
    if (!params.skip_plot_profile) {
        BAM_TO_BIGWIG(ch_bam_flagstat, ch_chrom_sizes)
        ch_bigwig   = BAM_TO_BIGWIG.out.bigwig
        ch_bedgraph = BAM_TO_BIGWIG.out.bedgraph
        ch_versions = ch_versions.mix(BAM_TO_BIGWIG.out.versions)
    }

    ch_plotprofile_table  = Channel.empty()
    ch_plotprofile_pdf    = Channel.empty()
    if (!params.skip_plot_profile) {
        DEEPTOOLS_PLOTS(
            ch_bigwig.map { meta, bw -> [ meta, bw ] },
            params.gene_bed ? Channel.value(file(params.gene_bed)) : Channel.empty(),
            params.tss_bed  ? Channel.value(file(params.tss_bed))  : Channel.empty()
        )
        ch_plotprofile_table = DEEPTOOLS_PLOTS.out.plotprofile_table
        ch_plotprofile_pdf   = DEEPTOOLS_PLOTS.out.plotprofile_pdf
        ch_versions = ch_versions.mix(DEEPTOOLS_PLOTS.out.versions)
    }

    ch_fingerprint_matrix = Channel.empty()
    if (!params.skip_plot_fingerprint) {
        ch_bam_for_fingerprint = ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam, bai ] }
        DEEPTOOLS_PLOTFINGERPRINT_LIB(ch_bam_for_fingerprint)
        ch_fingerprint_matrix = DEEPTOOLS_PLOTFINGERPRINT_LIB.out.matrix
        ch_versions = ch_versions.mix(DEEPTOOLS_PLOTFINGERPRINT_LIB.out.versions.first())
    }

    ch_fasta_ch = params.fasta ? Channel.value(file(params.fasta)) : Channel.empty()
    ch_gtf_ch   = params.gtf   ? Channel.value(file(params.gtf))   : Channel.empty()
    ch_macs_gsize = params.macs_gsize ?: 'hs'

    // peak_count_header, frip_score_header, peak_annotation_header — received via take:

    CALL_ANNOTATE_PEAKS(
        ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam, [] ] },
        ch_fasta_ch, ch_gtf_ch, ch_macs_gsize,
        '.mLb.clN_peaks.annotatePeaks.txt',
        ch_peak_count_header, ch_frip_score_header, ch_peak_annotation_header,
        params.narrow_peak, params.skip_peak_annotation, params.skip_peak_qc
    )
    ch_versions = ch_versions.mix(CALL_ANNOTATE_PEAKS.out.versions)

    ch_consensus_bed     = Channel.empty()
    ch_consensus_saf     = Channel.empty()
    ch_counts             = Channel.empty()
    ch_counts_summary     = Channel.empty()
    ch_deseq2_pca_txt     = Channel.empty()
    ch_deseq2_cluster_txt = Channel.empty()
    ch_deseq2_qc_pdf      = Channel.empty()

    if (!params.skip_consensus_peaks) {
        // deseq2_pca_header, deseq2_cluster_header — received via take:
        ch_bams_for_consensus = ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam ] }

        CONSENSUS_QUANTIFY_QC(
            CALL_ANNOTATE_PEAKS.out.peaks, ch_bams_for_consensus, ch_fasta_ch, ch_gtf_ch,
            ch_deseq2_pca_header, ch_deseq2_cluster_header,
            params.narrow_peak, params.skip_peak_annotation, params.skip_deseq2_qc
        )
        ch_consensus_bed     = CONSENSUS_QUANTIFY_QC.out.consensus_bed
        ch_consensus_saf     = CONSENSUS_QUANTIFY_QC.out.consensus_saf
        ch_counts             = CONSENSUS_QUANTIFY_QC.out.featurecounts_txt
        ch_counts_summary     = CONSENSUS_QUANTIFY_QC.out.featurecounts_summary
        ch_deseq2_pca_txt     = CONSENSUS_QUANTIFY_QC.out.deseq2_qc_pca_multiqc
        ch_deseq2_cluster_txt = CONSENSUS_QUANTIFY_QC.out.deseq2_qc_dists_multiqc
        ch_deseq2_qc_pdf      = CONSENSUS_QUANTIFY_QC.out.deseq2_qc_pdf
        ch_versions = ch_versions.mix(CONSENSUS_QUANTIFY_QC.out.versions)
    }

    ch_ataqv_json  = Channel.empty()
    ch_ataqv_html  = Channel.empty()
    if (!params.skip_ataqv) {
        ch_bam_peaks = ch_filtered_bam
            .map { meta, bam, bai, flagstat -> [ meta.id, meta, bam, bai ] }
            .join(CALL_ANNOTATE_PEAKS.out.peaks.map { meta, peaks -> [ meta.id, peaks ] }, by: 0)
            .map { id, meta, bam, bai, peaks -> [ meta, bam, bai, peaks ] }

        // autosomes — received via take: (emit empty if mito_name not set)
        ch_tss_bed = params.tss_bed ? Channel.value(file(params.tss_bed)) : Channel.empty()

        ATAQV_ATAQV_LIB(ch_bam_peaks, 'NA', params.mito_name ?: '', ch_tss_bed, [], ch_autosomes)
        ch_ataqv_json = ATAQV_ATAQV_LIB.out.json
        ch_versions = ch_versions.mix(ATAQV_ATAQV_LIB.out.versions.first())

        ATAQV_MKARV_LIB(ch_ataqv_json.collect { it[1] })
        ch_ataqv_html = ATAQV_MKARV_LIB.out.html
        ch_versions = ch_versions.mix(ATAQV_MKARV_LIB.out.versions)
    }

    CALL_ANNOTATE_PEAKS.out.peaks
        .map { meta, peaks ->
            if (peaks.size() == 0) { log.error "ERROR: ${meta.id} has 0 peaks called!" }
            else if (peaks.size() < 100) { log.warn "WARNING: ${meta.id} has < 100 peaks (${peaks.size()})" }
        }

    emit:
    complexity_metrics = ch_complexity_metrics
    preseq_curve       = ch_preseq_curve
    bigwig             = ch_bigwig
    bedgraph           = ch_bedgraph
    plotprofile_table  = ch_plotprofile_table
    plotprofile_pdf    = ch_plotprofile_pdf
    fingerprint_matrix = ch_fingerprint_matrix
    peaks              = CALL_ANNOTATE_PEAKS.out.peaks
    peaks_xls          = CALL_ANNOTATE_PEAKS.out.xls
    peaks_annotated    = CALL_ANNOTATE_PEAKS.out.homer_annotatepeaks
    frip_multiqc       = CALL_ANNOTATE_PEAKS.out.frip_multiqc
    peak_count_multiqc = CALL_ANNOTATE_PEAKS.out.peak_count_multiqc
    consensus_peaks    = ch_consensus_bed
    consensus_saf      = ch_consensus_saf
    counts             = ch_counts
    counts_summary     = ch_counts_summary
    deseq2_pca         = ch_deseq2_pca_txt
    deseq2_cluster     = ch_deseq2_cluster_txt
    deseq2_qc_pdf      = ch_deseq2_qc_pdf
    qc_report          = ch_ataqv_json
    qc_html            = ch_ataqv_html
    versions           = ch_versions
}

// ============================================================
// STANDALONE ENTRY — file-driven execution
// ============================================================
workflow {
    if (!params.bam) { error "ERROR: --bam is required. Provide filtered BAM files or glob." }
    if (!params.fasta) { error "ERROR: --fasta is required. Provide reference genome FASTA." }
    if (!params.gtf)   { log.warn "WARNING: --gtf not provided. HOMER annotation and featureCounts will be skipped." }

    // Build [meta, bam, bai, flagstat] channel from BAM glob
    bam_ch = Channel.fromPath(params.bam, checkIfExists: true)
        .filter { bam_file ->
            bam_file.getName().endsWith('.bam') &&
            !bam_file.getName().endsWith('.bam.bai')
        }
        .map { bam_file ->
            // Auto-detect BAI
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

            // Auto-detect flagstat
            def bam_stem = bam_file.toString().replaceAll(/\.bam$/, '')
            def fs1 = file(bam_file.toString() + '.flagstat')
            def fs2 = file("${bam_stem}.flagstat")
            def fs3 = file("${bam_stem}.flagstat.txt")
            def flagstat_file = null
            if (fs1.exists()) { flagstat_file = fs1 }
            else if (fs2.exists()) { flagstat_file = fs2 }
            else if (fs3.exists()) { flagstat_file = fs3 }
            if (!flagstat_file) {
                throw new IllegalArgumentException(
                    "ERROR: flagstat not found for ${bam_file.getName()}"
                )
            }

            def meta = [ id: bam_file.getBaseName() - ~/\.bam$/ ]
            tuple(meta, bam_file, bai_file, flagstat_file)
        }

    bam_ch = bam_ch.ifEmpty { error "ERROR: No BAM files found from --bam ${params.bam}" }

    def ch_gene_bed = params.gene_bed ? Channel.value(file(params.gene_bed)) : Channel.empty()
    def ch_gtf      = params.gtf      ? Channel.value(file(params.gtf))      : Channel.empty()
    def ch_blacklist = params.blacklist ? Channel.value(file(params.blacklist)) : Channel.empty()
    def ch_samplesheet = Channel.empty()

    // Compute pipeline root for assets/ — standalone-safe
    def pipeline_root = baseDir
    // MultiQC headers are singleton files — use Channel.value() to broadcast
    def ch_peak_count_header    = Channel.value(file("${pipeline_root}/assets/multiqc/merged_library_peak_count_header.txt", checkIfExists: true))
    def ch_frip_score_header    = Channel.value(file("${pipeline_root}/assets/multiqc/merged_library_frip_score_header.txt", checkIfExists: true))
    def ch_peak_annotation_header = Channel.value(file("${pipeline_root}/assets/multiqc/merged_library_peak_annotation_header.txt", checkIfExists: true))
    def ch_deseq2_pca_header    = Channel.value(file("${pipeline_root}/assets/multiqc/merged_library_deseq2_pca_header.txt", checkIfExists: true))
    def ch_deseq2_cluster_header = Channel.value(file("${pipeline_root}/assets/multiqc/merged_library_deseq2_clustering_header.txt", checkIfExists: true))
    // Singleton reference files: use Channel.value() to broadcast to all samples.
    // Queue channels (Channel.fromPath) would be consumed by the first sample only.
    def assets_dir = "${pipeline_root}/assets"
    def autosomes_file  = params.autosomes  ?: "${assets_dir}/autosomes.txt"
    def chrom_sizes_file = params.chrom_sizes ?: "${assets_dir}/chrom.sizes"
    def autosomes_path  = file(autosomes_file)
    def chrom_sizes_path = file(chrom_sizes_file)
    if (!autosomes_path.exists())  { error "ERROR: autosomes file not found: ${autosomes_path}" }
    if (!chrom_sizes_path.exists()) { error "ERROR: chrom.sizes not found: ${chrom_sizes_path}" }
    def ch_autosomes  = Channel.value(autosomes_path)
    def ch_chrom_sizes = Channel.value(chrom_sizes_path)

    ATAC_COMPLEXITY_QC(bam_ch, ch_gene_bed, ch_gtf, ch_blacklist, ch_samplesheet,
        ch_peak_count_header, ch_frip_score_header, ch_peak_annotation_header,
        ch_deseq2_pca_header, ch_deseq2_cluster_header, ch_autosomes, ch_chrom_sizes)
}
