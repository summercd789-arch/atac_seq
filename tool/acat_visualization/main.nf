//
// ACAT_VISUALIZATION: IGV Session + MultiQC Report
// Stages 27-28 in the ATAC-seq pipeline
//
// Composes: IGV, MULTIQC, CUSTOM_DUMPSOFTWAREVERSIONS
//

include { IGV                         } from '../../../modules/local/igv'
include { MULTIQC                     } from '../../../modules/local/multiqc'
include { CUSTOM_DUMPSOFTWAREVERSIONS } from '../../../modules/nf-core/custom/dumpsoftwareversions/main'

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
    if (!params.skip_igv) {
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
        // MultiQC config
        ch_multiqc_config = file("${projectDir}/assets/multiqc_config.yml")
        ch_multiqc_custom_config = params.multiqc_config ? file(params.multiqc_config) : []

        // Collect all QC files
        MULTIQC(
            Channel.value(file(ch_multiqc_config)),
            Channel.value(ch_multiqc_custom_config),
            Channel.empty(),                                                // software_versions
            Channel.empty(),                                                // workflow_summary

            ch_fastqc_reports.collect { it[1] }.ifEmpty([]),               // fastqc
            ch_trim_reports.collect { it[1] }.ifEmpty([]),                 // trimgalore/fastqc
            ch_trim_reports.collect { it[1] }.ifEmpty([]),                  // trimgalore

            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // alignment/library
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // alignment/library
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // alignment/library

            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // unfiltered stats
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // unfiltered flagstat
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // unfiltered idxstats
            ch_complexity_metrics.collect { it[1] }.ifEmpty([]),            // picard_metrics

            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // filtered stats
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // filtered flagstat
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // filtered idxstats
            ch_complexity_metrics.collect { it[1] }.ifEmpty([]),            // filtered picard_metrics

            ch_preseq_data.collect { it[1] }.ifEmpty([]),                  // preseq

            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // deeptools
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // deeptools

            ch_peak_files.collect { it[1] }.ifEmpty([]),                  // macs2 peaks
            ch_peak_files.collect { it[1] }.ifEmpty([]),                  // macs2 peaks
            ch_peak_files.collect { it[1] }.ifEmpty([]),                  // macs2 annotation
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // featurecounts

            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // replicate stats
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // replicate flagstat
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // replicate idxstats
            ch_complexity_metrics.collect { it[1] }.ifEmpty([]),            // replicate picard

            ch_peak_files.collect { it[1] }.ifEmpty([]),                  // replicate peaks
            ch_peak_files.collect { it[1] }.ifEmpty([]),                  // replicate peaks
            ch_peak_files.collect { it[1] }.ifEmpty([]),                  // replicate annotation
            ch_flagstat_reports.collect { it[1] }.ifEmpty([]),             // replicate featurecounts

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
