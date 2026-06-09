//
// ACAT_VISUALIZATION: IGV Session + MultiQC Report
// Stages 27-28 in the ATAC-seq pipeline
//
// Reference files: params.fasta resolved via --genome <key> from nextflow.config
//
// Composes: IGV, MULTIQC, CUSTOM_DUMPSOFTWAREVERSIONS
//

include { IGV                         } from '../../modules/local/igv'
include { MULTIQC                     } from '../../modules/local/multiqc'
include { CUSTOM_DUMPSOFTWAREVERSIONS } from '../../modules/nf-core/custom/dumpsoftwareversions/main'

workflow ACAT_VISUALIZATION {
    take:
    ch_bam_files          // channel: [ val(meta), path(bam), path(bai) ]
    ch_bigwig_files       // channel: [ val(meta), path(bw) ]
    ch_peak_files         // channel: [ val(meta), path(narrowPeak) ]
    ch_genome_fasta       // path: genome.fa
    ch_fastqc_reports     // channel: [ val(meta), path(zip) ]
    ch_trim_reports       // channel: [ val(meta), path(txt) ]
    ch_alignment_metrics  // channel: [ val(meta), path(metrics) ]
    ch_complexity_metrics // channel: [ val(meta), path(metrics) ]
    ch_preseq_data        // channel: [ val(meta), path(curve) ]
    ch_flagstat_reports   // channel: [ val(meta), path(flagstat) ]

    main:
    ch_versions = Channel.empty()

    //
    // Step 27: IGV session file
    //
    ch_igv_session = Channel.empty()
    // Fix: null-guard — skip IGV if fasta not available
    if (!params.skip_igv && params.fasta) {
        IGV(
            file(params.fasta),
            Channel.empty(),                                   // fai (auto-detect)
            ch_bigwig_files.collect { it[1] }.ifEmpty([]),    // bigWig library
            ch_peak_files.collect { it[1] }.ifEmpty([]),      // peak library
            Channel.empty(),                                   // consensus library
            Channel.empty(),                                   // bigWig replicate
            Channel.empty(),                                   // peak replicate
            Channel.empty(),                                   // consensus replicate
            'merged_library/bigwig',
            'merged_library/macs2/narrow_peak',
            'merged_library/macs2/narrow_peak/consensus',
            'merged_replicate/bigwig',
            'merged_replicate/macs2/narrow_peak',
            'merged_replicate/macs2/narrow_peak/consensus'
        )
        ch_igv_session = IGV.out.xml
        ch_versions = ch_versions.mix(IGV.out.versions)
    }

    //
    // Step 28: MultiQC report
    //
    ch_multiqc_report = Channel.empty()
    ch_multiqc_data   = Channel.empty()
    if (!params.skip_multiqc) {
        // MultiQC config (Dimension 6: value channels)
        ch_multiqc_config = Channel.value(file("${projectDir}/assets/multiqc_config.yml"))
        ch_multiqc_custom_config = params.multiqc_config ? Channel.value(file(params.multiqc_config)) : Channel.empty()

        // Dimension 6+7: Pre-collect QC channels ONCE to prevent exhaustion
        // Each queue channel is consumed via .collect() exactly once, then reused as value
        ch_fastqc_collected    = ch_fastqc_reports.collect { it[1] }.ifEmpty([])
        ch_trim_collected      = ch_trim_reports.collect { it[1] }.ifEmpty([])
        ch_flagstat_collected  = ch_flagstat_reports.collect { it[1] }.ifEmpty([])
        ch_metrics_collected   = ch_complexity_metrics.collect { it[1] }.ifEmpty([])
        ch_preseq_collected    = ch_preseq_data.collect { it[1] }.ifEmpty([])
        ch_peaks_collected     = ch_peak_files.collect { it[1] }.ifEmpty([])

        // Collect all QC files — reuse pre-collected value channels
        MULTIQC(
            ch_multiqc_config,
            ch_multiqc_custom_config,
            Channel.empty(),                                                // software_versions
            Channel.empty(),                                                // workflow_summary

            ch_fastqc_collected,                                            // fastqc
            ch_trim_collected,                                              // trimgalore/fastqc
            ch_trim_collected,                                              // trimgalore

            ch_flagstat_collected,                                          // alignment/library
            ch_flagstat_collected,                                          // alignment/library
            ch_flagstat_collected,                                          // alignment/library

            ch_flagstat_collected,                                          // unfiltered stats
            ch_flagstat_collected,                                          // unfiltered flagstat
            ch_flagstat_collected,                                          // unfiltered idxstats
            ch_metrics_collected,                                           // picard_metrics

            ch_flagstat_collected,                                          // filtered stats
            ch_flagstat_collected,                                          // filtered flagstat
            ch_flagstat_collected,                                          // filtered idxstats
            ch_metrics_collected,                                           // filtered picard_metrics

            ch_preseq_collected,                                            // preseq

            ch_flagstat_collected,                                          // deeptools
            ch_flagstat_collected,                                          // deeptools

            ch_peaks_collected,                                             // macs2 peaks
            ch_peaks_collected,                                             // macs2 peaks
            ch_peaks_collected,                                             // macs2 annotation
            ch_flagstat_collected,                                          // featurecounts

            ch_flagstat_collected,                                          // replicate stats
            ch_flagstat_collected,                                          // replicate flagstat
            ch_flagstat_collected,                                          // replicate idxstats
            ch_metrics_collected,                                           // replicate picard

            ch_peaks_collected,                                             // replicate peaks
            ch_peaks_collected,                                             // replicate peaks
            ch_peaks_collected,                                             // replicate annotation
            ch_flagstat_collected,                                          // replicate featurecounts

            Channel.empty(),                                                // deseq2 library pca
            Channel.empty(),                                                // deseq2 library dists
            Channel.empty(),                                                // deseq2 replicate pca
            Channel.empty()                                                 // deseq2 replicate dists
        )
        ch_multiqc_report = MULTIQC.out.report
        ch_multiqc_data   = MULTIQC.out.data
        ch_versions = ch_versions.mix(MULTIQC.out.versions)
    }

    //
    // Collect software versions
    //
    CUSTOM_DUMPSOFTWAREVERSIONS(
        ch_versions.unique().collectFile(name: 'collated_versions.yml')
    )

    emit:
    igv_session    = ch_igv_session    // channel: [ path(xml) ]
    multiqc_report = ch_multiqc_report // channel: [ path(html) ]
    multiqc_data   = ch_multiqc_data   // channel: [ path(data/) ]
    versions       = ch_versions       // channel: [ path(versions.yml) ]
}
