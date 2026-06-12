#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

//
// ATAC_VISUALIZATION: IGV Session + MultiQC Report
// Stages 27-28 in the ATAC-seq pipeline
//
// Standalone (results_dir mode): nextflow run tool/atac_visualization/main.nf --results_dir results/ --genome hg38 -profile singularity
// Standalone (channel mode):     nextflow run tool/atac_visualization/main.nf --bigwig "*.bw" --peaks "*.narrowPeak" --fasta ref.fa -profile singularity
//

include { IGV                         } from '../../modules/local/igv'
include { MULTIQC                     } from '../../modules/local/multiqc'
include { CUSTOM_DUMPSOFTWAREVERSIONS } from '../../modules/nf-core/custom/dumpsoftwareversions/main'

workflow ATAC_VISUALIZATION {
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
    ch_multiqc_config      // path: multiqc_config.yml

    main:
    ch_versions = Channel.empty()

    ch_igv_session = Channel.empty()
    if (!params.skip_igv && params.fasta) {
        IGV(
            file(params.fasta),
            Channel.empty(),
            ch_bigwig_files.collect { it[1] }.ifEmpty([]),
            ch_peak_files.collect { it[1] }.ifEmpty([]),
            Channel.empty(),
            Channel.empty(),
            Channel.empty(),
            Channel.empty(),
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

    ch_multiqc_report = Channel.empty()
    ch_multiqc_data   = Channel.empty()
    if (!params.skip_multiqc) {
        // multiqc_config — received via take: param
        ch_multiqc_custom_config = params.multiqc_config ? Channel.value(file(params.multiqc_config)) : Channel.empty()

        ch_fastqc_collected    = ch_fastqc_reports.collect { it[1] }.ifEmpty([])
        ch_trim_collected      = ch_trim_reports.collect { it[1] }.ifEmpty([])
        ch_flagstat_collected  = ch_flagstat_reports.collect { it[1] }.ifEmpty([])
        ch_metrics_collected   = ch_complexity_metrics.collect { it[1] }.ifEmpty([])
        ch_preseq_collected    = ch_preseq_data.collect { it[1] }.ifEmpty([])
        ch_peaks_collected     = ch_peak_files.collect { it[1] }.ifEmpty([])

        MULTIQC(
            ch_multiqc_config,
            ch_multiqc_custom_config,
            Channel.empty(), Channel.empty(),
            ch_fastqc_collected, ch_trim_collected, ch_trim_collected,
            ch_flagstat_collected, ch_flagstat_collected, ch_flagstat_collected,
            ch_flagstat_collected, ch_flagstat_collected, ch_flagstat_collected, ch_metrics_collected,
            ch_flagstat_collected, ch_flagstat_collected, ch_flagstat_collected, ch_metrics_collected,
            ch_preseq_collected,
            ch_flagstat_collected, ch_flagstat_collected,
            ch_peaks_collected, ch_peaks_collected, ch_peaks_collected, ch_flagstat_collected,
            ch_flagstat_collected, ch_flagstat_collected, ch_flagstat_collected, ch_metrics_collected,
            ch_peaks_collected, ch_peaks_collected, ch_peaks_collected, ch_flagstat_collected,
            Channel.empty(), Channel.empty(), Channel.empty(), Channel.empty()
        )
        ch_multiqc_report = MULTIQC.out.report
        ch_multiqc_data   = MULTIQC.out.data
        ch_versions = ch_versions.mix(MULTIQC.out.versions)
    }

    CUSTOM_DUMPSOFTWAREVERSIONS(
        ch_versions.unique().collectFile(name: 'collated_versions.yml')
    )

    emit:
    igv_session    = ch_igv_session
    multiqc_report = ch_multiqc_report
    multiqc_data   = ch_multiqc_data
    versions       = ch_versions
}

// ============================================================
// STANDALONE ENTRY — results_dir-driven execution
// ============================================================
workflow {
    if (!params.results_dir && !params.bigwig) {
        error "ERROR: --results_dir or --bigwig is required. Provide a results directory or bigWig files."
    }

    // Validate results_dir if provided — results_dir is a directory, not a glob
    if (params.results_dir) {
        def results_dir_path = new File(params.results_dir)
        if (!results_dir_path.exists() || !results_dir_path.isDirectory()) {
            error "ERROR: results_dir not found or not a directory: ${params.results_dir}"
        }
    }

    // Build channels from files/results_dir
    def ch_bigwig = params.bigwig
        ? Channel.fromPath(params.bigwig, checkIfExists: true)
            .filter { it.getName().endsWith('.bw') || it.getName().endsWith('.bigWig') }
            .map { bw -> [ [id: bw.getBaseName()], bw ] }
        : Channel.empty()

    def ch_peaks = params.peaks
        ? Channel.fromPath(params.peaks, checkIfExists: true)
            .filter { it.getName().endsWith('.narrowPeak') || it.getName().endsWith('.broadPeak') || it.getName().endsWith('.bed') }
            .map { p -> [ [id: p.getBaseName()], p ] }
        : Channel.empty()

    // Auto-discover from results_dir if provided
    if (params.results_dir) {
        if (ch_bigwig.ifEmpty([]).toList().size() == 0) {
            def bw_dir = file("${params.results_dir}")
            def bw_files = []
            bw_dir.eachFileRecurse { f ->
                if (f.name.endsWith('.bw') || f.name.endsWith('.bigWig')) { bw_files << f }
            }
            if (bw_files.size() > 0) {
                ch_bigwig = Channel.fromList(bw_files).map { bw -> [ [id: bw.baseName], bw ] }
            }
        }
        if (ch_peaks.ifEmpty([]).toList().size() == 0) {
            def pk_dir = file("${params.results_dir}")
            def pk_files = []
            pk_dir.eachFileRecurse { f ->
                if (f.name.endsWith('.narrowPeak') || f.name.endsWith('.broadPeak')) { pk_files << f }
            }
            if (pk_files.size() > 0) {
                ch_peaks = Channel.fromList(pk_files).map { p -> [ [id: p.baseName], p ] }
            }
        }
    }

    // Compute pipeline root for assets/
    def pipeline_root = file("${baseDir}/../..").toRealPath()

    // All other channels are passed empty for standalone mode
    ATAC_VISUALIZATION(
        Channel.empty(),           // bam files
        ch_bigwig,
        ch_peaks,
        Channel.empty(),           // genome fasta
        Channel.empty(),           // fastqc
        Channel.empty(),           // trim reports
        Channel.empty(),           // alignment metrics
        Channel.empty(),           // complexity metrics
        Channel.empty(),           // preseq
        Channel.empty(),           // flagstat
        Channel.fromPath("${pipeline_root}/assets/multiqc_config.yml", checkIfExists: true)
    )
}
