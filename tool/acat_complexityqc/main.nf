//
// ACAT_COMPLEXITYQC: Complexity QC, bigWig, Peak Calling, Annotation,
//                    Consensus Peaks, Differential Accessibility, ATAC QC Report
// Stages 8-17 in the ATAC-seq pipeline
//
// Reference files: params.fasta, params.gtf resolved via --genome <key> from nextflow.config
//
// Composes multiple nf-core subworkflows and modules
//

// QC modules
include { PICARD_COLLECTMULTIPLEMETRICS as PICARD_COLLECTMULTIPLEMETRICS_LIB } from '../../modules/nf-core/picard/collectmultiplemetrics/main'
include { PRESEQ_LCEXTRAP               as PRESEQ_LCEXTRAP_LIB               } from '../../modules/nf-core/preseq/lcextrap/main'

// bigWig generation
include { BAM_BEDGRAPH_BIGWIG_BEDTOOLS_UCSC as BAM_TO_BIGWIG } from '../../subworkflows/local/bam_bedgraph_bigwig_bedtools_ucsc'

// deepTools plots
include { BIGWIG_PLOT_DEEPTOOLS as DEEPTOOLS_PLOTS } from '../../subworkflows/local/bigwig_plot_deeptools'

// Peak calling + annotation
include { BAM_PEAKS_CALL_QC_ANNOTATE_MACS2_HOMER as CALL_ANNOTATE_PEAKS } from '../../subworkflows/local/bam_peaks_call_qc_annotate_macs2_homer'

// Consensus + quantification + DESeq2 QC
include { BED_CONSENSUS_QUANTIFY_QC_BEDTOOLS_FEATURECOUNTS_DESEQ2 as CONSENSUS_QUANTIFY_QC } from '../../subworkflows/local/bed_consensus_quantify_qc_bedtools_featurecounts_deseq2'

// ATAC-specific QC
include { ATAQV_ATAQV as ATAQV_ATAQV_LIB } from '../../modules/nf-core/ataqv/ataqv/main'
include { ATAQV_MKARV as ATAQV_MKARV_LIB } from '../../modules/nf-core/ataqv/mkarv/main'

// deepTools fingerprint plot
include { DEEPTOOLS_PLOTFINGERPRINT as DEEPTOOLS_PLOTFINGERPRINT_LIB } from '../../modules/nf-core/deeptools/plotfingerprint/main'

workflow ACAT_COMPLEXITYQC {
    take:
    ch_filtered_bam       // channel: [ val(meta), path(bam), path(bai), path(flagstat) ]
    ch_gene_bed           // path: genes.bed
    ch_genome_annotation  // path: genome.gtf
    ch_blacklist          // path: blacklist.bed (optional)
    ch_samplesheet        // path: samplesheet.csv

    main:
    ch_versions = Channel.empty()

    // Extract BAM / BAM+flagstat views for downstream modules.
    ch_bam_only = ch_filtered_bam
        .map { meta, bam, bai, flagstat -> [ meta, bam ] }
    ch_bam_flagstat = ch_filtered_bam
        .map { meta, bam, bai, flagstat -> [ meta, bam, flagstat ] }

    //
    // Step 8: Complexity QC
    //
    ch_complexity_metrics = Channel.empty()
    ch_preseq_curve       = Channel.empty()

    // Picard CollectAlignmentSummaryMetrics
    // Fix: null-guard params.fasta before file() to prevent NPE
    if (!params.skip_picard_metrics && params.fasta) {
        PICARD_COLLECTMULTIPLEMETRICS_LIB(
            ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam, [] ] },
            Channel.value([ [:], file(params.fasta) ]),
            Channel.empty()
        )
        ch_complexity_metrics = PICARD_COLLECTMULTIPLEMETRICS_LIB.out.metrics
        ch_versions = ch_versions.mix(PICARD_COLLECTMULTIPLEMETRICS_LIB.out.versions.first())
    }

    // Preseq complexity estimation
    if (!params.skip_preseq) {
        PRESEQ_LCEXTRAP_LIB(ch_bam_only)
        ch_preseq_curve = PRESEQ_LCEXTRAP_LIB.out.lc_extrap
        ch_versions = ch_versions.mix(PRESEQ_LCEXTRAP_LIB.out.versions.first())
    }

    //
    // Step 9: Create normalized bigWig (scaled to 1M reads)
    // Fix: reuse ch_bam_only instead of re-mapping from ch_filtered_bam
    ch_bigwig     = Channel.empty()
    ch_bedgraph   = Channel.empty()
    if (!params.skip_plot_profile) {
        BAM_TO_BIGWIG(
            ch_bam_flagstat,
            Channel.empty()  // chrom_sizes will be auto-detected
        )
        ch_bigwig   = BAM_TO_BIGWIG.out.bigwig
        ch_bedgraph = BAM_TO_BIGWIG.out.bedgraph
        ch_versions = ch_versions.mix(BAM_TO_BIGWIG.out.versions)
    }

    //
    // Step 10: Gene-body meta-profile (deepTools)
    //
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

    //
    // Step 11: Genome-wide enrichment (fingerprint plot via deepTools)
    //
    ch_fingerprint_matrix = Channel.empty()
    if (!params.skip_plot_fingerprint) {
        ch_bam_for_fingerprint = ch_filtered_bam
            .map { meta, bam, bai, flagstat -> [ meta, bam, bai ] }
        DEEPTOOLS_PLOTFINGERPRINT_LIB(ch_bam_for_fingerprint)
        ch_fingerprint_matrix = DEEPTOOLS_PLOTFINGERPRINT_LIB.out.matrix
        ch_versions = ch_versions.mix(DEEPTOOLS_PLOTFINGERPRINT_LIB.out.versions.first())
    }

    //
    // Steps 12-13: Peak Calling (MACS2) + Annotation (HOMER)
    //
    // Prepare channels — Fix: null-guard file() calls
    ch_fasta_ch = params.fasta ? Channel.value(file(params.fasta)) : Channel.empty()
    ch_gtf_ch   = params.gtf   ? Channel.value(file(params.gtf))   : Channel.empty()
    ch_macs_gsize = params.macs_gsize ?: 'hs'

    // MultiQC header files for peak QC
    // Dimension 6: value channels for shared resources — single-read, multi-consumer
    ch_peak_count_header    = Channel.value(file("${projectDir}/assets/multiqc/merged_library_peak_count_header.txt"))
    ch_frip_score_header    = Channel.value(file("${projectDir}/assets/multiqc/merged_library_frip_score_header.txt"))
    ch_peak_annotation_header = Channel.value(file("${projectDir}/assets/multiqc/merged_library_peak_annotation_header.txt"))

    CALL_ANNOTATE_PEAKS(
        ch_filtered_bam.map { meta, bam, bai, flagstat -> [ meta, bam, [] ] },
        ch_fasta_ch,
        ch_gtf_ch,
        ch_macs_gsize,
        '.mLb.clN_peaks.annotatePeaks.txt',
        ch_peak_count_header,
        ch_frip_score_header,
        ch_peak_annotation_header,
        params.narrow_peak,
        params.skip_peak_annotation,
        params.skip_peak_qc
    )
    ch_versions = ch_versions.mix(CALL_ANNOTATE_PEAKS.out.versions)

    //
    // Steps 14-16: Consensus Peaks, Count Reads, Differential Accessibility
    //
    ch_consensus_bed       = Channel.empty()
    ch_consensus_saf       = Channel.empty()
    ch_counts               = Channel.empty()
    ch_counts_summary       = Channel.empty()
    ch_deseq2_pca_txt       = Channel.empty()
    ch_deseq2_cluster_txt   = Channel.empty()
    ch_deseq2_qc_pdf        = Channel.empty()

    if (!params.skip_consensus_peaks) {
        ch_deseq2_pca_header = Channel.value(file("${projectDir}/assets/multiqc/merged_library_deseq2_pca_header.txt"))
        ch_deseq2_cluster_header = Channel.value(file("${projectDir}/assets/multiqc/merged_library_deseq2_clustering_header.txt"))

        // Group BAMs by sample for consensus
        ch_bams_for_consensus = ch_filtered_bam
            .map { meta, bam, bai, flagstat -> [ meta, bam ] }

        CONSENSUS_QUANTIFY_QC(
            CALL_ANNOTATE_PEAKS.out.peaks,
            ch_bams_for_consensus,
            ch_fasta_ch,
            ch_gtf_ch,
            ch_deseq2_pca_header,
            ch_deseq2_cluster_header,
            params.narrow_peak,
            params.skip_peak_annotation,
            params.skip_deseq2_qc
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

    //
    // Step 17: ATAC-seq QC Report (ataqv)
    //
    ch_ataqv_json  = Channel.empty()
    ch_ataqv_html  = Channel.empty()
    if (!params.skip_ataqv) {
        // Create channel: [ meta, bam, bai, peak_file ].
        // Join on meta.id rather than the whole meta map so channel merges remain
        // stable after process boundaries and preserve the tuple expected by ATAQV.
        ch_bam_peaks = ch_filtered_bam
            .map { meta, bam, bai, flagstat -> [ meta.id, meta, bam, bai ] }
            .join(CALL_ANNOTATE_PEAKS.out.peaks.map { meta, peaks -> [ meta.id, peaks ] }, by: 0)
            .map { id, meta, bam, bai, peaks -> [ meta, bam, bai, peaks ] }

        // Fix: params.mito_name is a String, not a file path
        // Use truthiness check on the string value, not file() which always returns a Path
        ch_autosomes = params.mito_name
            ? Channel.value(file("${projectDir}/assets/autosomes.txt"))
            : Channel.empty()
        ch_tss_bed = params.tss_bed ? Channel.value(file(params.tss_bed)) : Channel.empty()

        ATAQV_ATAQV_LIB(
            ch_bam_peaks,
            'NA',
            params.mito_name ?: '',
            ch_tss_bed,
            [],
            ch_autosomes
        )
        ch_ataqv_json = ATAQV_ATAQV_LIB.out.json
        ch_versions = ch_versions.mix(ATAQV_ATAQV_LIB.out.versions.first())

        ATAQV_MKARV_LIB(
            ch_ataqv_json.collect { it[1] }
        )
        ch_ataqv_html = ATAQV_MKARV_LIB.out.html
        ch_versions = ch_versions.mix(ATAQV_MKARV_LIB.out.versions)
    }

    //
    // WARNING: Check peak count
    //
    CALL_ANNOTATE_PEAKS.out.peaks
        .map { meta, peaks ->
            if (peaks.size() == 0) {
                log.error "ERROR: ${meta.id} has 0 peaks called!"
            } else if (peaks.size() < 100) {
                log.warn "WARNING: ${meta.id} has < 100 peaks (${peaks.size()})"
            }
        }

    emit:
    complexity_metrics = ch_complexity_metrics               // channel: [ val(meta), path(metrics) ]
    preseq_curve       = ch_preseq_curve                     // channel: [ val(meta), path(curve) ]
    bigwig             = ch_bigwig                           // channel: [ val(meta), path(bw) ]
    bedgraph           = ch_bedgraph                         // channel: [ val(meta), path(bedgraph) ]
    plotprofile_table  = ch_plotprofile_table                // channel: [ val(meta), path(table) ]
    plotprofile_pdf    = ch_plotprofile_pdf                  // channel: [ val(meta), path(pdf) ]
    fingerprint_matrix = ch_fingerprint_matrix               // channel: [ val(meta), path(matrix) ]

    peaks              = CALL_ANNOTATE_PEAKS.out.peaks       // channel: [ val(meta), path(peaks) ]
    peaks_xls          = CALL_ANNOTATE_PEAKS.out.xls         // channel: [ val(meta), path(xls) ]
    peaks_annotated    = CALL_ANNOTATE_PEAKS.out.homer_annotatepeaks  // channel: [ val(meta), path(txt) ]
    frip_multiqc       = CALL_ANNOTATE_PEAKS.out.frip_multiqc        // channel: [ val(meta), path(frip) ]
    peak_count_multiqc = CALL_ANNOTATE_PEAKS.out.peak_count_multiqc  // channel: [ val(meta), path(count) ]

    consensus_peaks    = ch_consensus_bed                    // channel: [ path(bed) ]
    consensus_saf      = ch_consensus_saf                    // channel: [ path(saf) ]
    counts             = ch_counts                            // channel: [ path(counts) ]
    counts_summary     = ch_counts_summary                    // channel: [ path(summary) ]
    deseq2_pca         = ch_deseq2_pca_txt                    // channel: [ path(txt) ]
    deseq2_cluster     = ch_deseq2_cluster_txt                // channel: [ path(txt) ]
    deseq2_qc_pdf      = ch_deseq2_qc_pdf                     // channel: [ path(pdf) ]

    qc_report          = ch_ataqv_json                        // channel: [ val(meta), path(json) ]
    qc_html            = ch_ataqv_html                        // channel: [ path(html) ]

    versions           = ch_versions                          // channel: [ path(versions.yml) ]
}
