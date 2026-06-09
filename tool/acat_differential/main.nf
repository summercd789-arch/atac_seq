//
// ACAT_DIFFERENTIAL: Peak Calling + Annotation + Consensus + Counting + Differential
//                    for Merged Replicates
// Stages 22-26 in the ATAC-seq pipeline
//
// Reference files: params.fasta, params.gtf resolved via --genome <key> from nextflow.config
//
// Composes: BAM_PEAKS_CALL_QC_ANNOTATE_MACS2_HOMER,
//           BED_CONSENSUS_QUANTIFY_QC_BEDTOOLS_FEATURECOUNTS_DESEQ2
//

include { BAM_PEAKS_CALL_QC_ANNOTATE_MACS2_HOMER as CALL_ANNOTATE_PEAKS_MERGED } from '../../subworkflows/local/bam_peaks_call_qc_annotate_macs2_homer'
include { BED_CONSENSUS_QUANTIFY_QC_BEDTOOLS_FEATURECOUNTS_DESEQ2 as CONSENSUS_QUANTIFY_QC_MERGED } from '../../subworkflows/local/bed_consensus_quantify_qc_bedtools_featurecounts_deseq2'

workflow ACAT_DIFFERENTIAL {
    take:
    ch_merged_bam         // channel: [ val(meta), path(bam), path(bai) ]
                           // meta must contain: id, group
    ch_genome_annotation  // path: genome.gtf
    ch_blacklist          // path: blacklist.bed (optional)
    ch_samplesheet        // path: samplesheet.csv
    ch_comparison         // path: comparison.csv (optional; contrast/treatment/control)

    main:
    ch_versions = Channel.empty()

    // Fix: null-guard file() calls to prevent NPE at runtime
    ch_fasta_ch   = params.fasta ? Channel.value(file(params.fasta)) : Channel.empty()
    ch_gtf_ch     = params.gtf   ? Channel.value(file(params.gtf))   : Channel.empty()
    ch_macs_gsize = params.macs_gsize ?: 'hs'

    //
    // Steps 22-23: Call peaks (MACS2) + Annotate (HOMER) on merged replicates
    //
    ch_peak_count_header    = Channel.value(file("${projectDir}/assets/multiqc/merged_replicate_peak_count_header.txt"))
    ch_frip_score_header    = Channel.value(file("${projectDir}/assets/multiqc/merged_replicate_frip_score_header.txt"))
    ch_peak_annotation_header = Channel.value(file("${projectDir}/assets/multiqc/merged_replicate_peak_annotation_header.txt"))

    CALL_ANNOTATE_PEAKS_MERGED(
        ch_merged_bam.map { meta, bam, bai -> [ meta, bam, [] ] },
        ch_fasta_ch,
        ch_gtf_ch,
        ch_macs_gsize,
        '.mRp.clN_peaks.annotatePeaks.txt',
        ch_peak_count_header,
        ch_frip_score_header,
        ch_peak_annotation_header,
        params.narrow_peak,
        params.skip_peak_annotation,
        params.skip_peak_qc
    )
    ch_versions = ch_versions.mix(CALL_ANNOTATE_PEAKS_MERGED.out.versions)

    //
    // Steps 24-26: Consensus peakset, Count reads, Differential accessibility
    //
    ch_consensus_bed     = Channel.empty()
    ch_consensus_saf     = Channel.empty()
    ch_counts             = Channel.empty()
    ch_counts_summary     = Channel.empty()
    ch_deseq2_pca_txt     = Channel.empty()
    ch_deseq2_cluster_txt = Channel.empty()
    ch_deseq2_qc_pdf      = Channel.empty()

    if (!params.skip_consensus_peaks) {
        ch_deseq2_pca_header    = Channel.value(file("${projectDir}/assets/multiqc/merged_replicate_deseq2_pca_header.txt"))
        ch_deseq2_cluster_header = Channel.value(file("${projectDir}/assets/multiqc/merged_replicate_deseq2_clustering_header.txt"))

        // Group BAMs for consensus quantification
        ch_bams_for_consensus = ch_merged_bam
            .map { meta, bam, bai -> [ meta, bam ] }

        CONSENSUS_QUANTIFY_QC_MERGED(
            CALL_ANNOTATE_PEAKS_MERGED.out.peaks,
            ch_bams_for_consensus,
            ch_fasta_ch,
            ch_gtf_ch,
            ch_deseq2_pca_header,
            ch_deseq2_cluster_header,
            params.narrow_peak,
            params.skip_peak_annotation,
            params.skip_deseq2_qc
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

    //
    // WARNING: Check peak count
    //
    CALL_ANNOTATE_PEAKS_MERGED.out.peaks
        .map { meta, peaks ->
            if (peaks.size() == 0) {
                log.error "ERROR: ${meta.id} (merged) has 0 peaks called!"
            } else if (peaks.size() < 100) {
                log.warn "WARNING: ${meta.id} (merged) has < 100 peaks (${peaks.size()})"
            }
        }

    emit:
    peaks              = CALL_ANNOTATE_PEAKS_MERGED.out.peaks                // channel: [ val(meta), path(peaks) ]
    peaks_xls          = CALL_ANNOTATE_PEAKS_MERGED.out.xls                  // channel: [ val(meta), path(xls) ]
    peaks_annotated    = CALL_ANNOTATE_PEAKS_MERGED.out.homer_annotatepeaks  // channel: [ val(meta), path(txt) ]
    frip_multiqc       = CALL_ANNOTATE_PEAKS_MERGED.out.frip_multiqc         // channel: [ val(meta), path(frip) ]
    peak_count_multiqc = CALL_ANNOTATE_PEAKS_MERGED.out.peak_count_multiqc   // channel: [ val(meta), path(count) ]

    consensus_peaks    = ch_consensus_bed                                     // channel: [ path(bed) ]
    consensus_saf      = ch_consensus_saf                                     // channel: [ path(saf) ]
    counts             = ch_counts                                             // channel: [ path(counts) ]
    counts_summary     = ch_counts_summary                                     // channel: [ path(summary) ]
    deseq2_pca         = ch_deseq2_pca_txt                                     // channel: [ path(txt) ]
    deseq2_cluster     = ch_deseq2_cluster_txt                                 // channel: [ path(txt) ]
    deseq2_qc_pdf      = ch_deseq2_qc_pdf                                      // channel: [ path(pdf) ]

    versions           = ch_versions                                           // channel: [ path(versions.yml) ]
}
