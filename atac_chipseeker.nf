nextflow.enable.dsl = 2

include { VALIDATE_ATAC_TOOL_METADATA as VALIDATE_CHIPSEEKER_METADATA } from './modules/local/validate_atac_tool_metadata'
include { CHIPSEEKER_ANNOTATE_ENRICH } from './modules/local/chipseeker_annotate_enrich'

workflow ATAC_CHIPSEEKER {
    main:
    if (!params.chipseeker_peak_metadata) {
        error "Missing required parameter: --chipseeker_peak_metadata"
    }
    if (!params.genome) {
        error "Missing required parameter: --genome"
    }

    def genome_registry = params.genomes ?: [:]
    def genome_cfg = genome_registry[params.genome]
    if (genome_cfg == null) {
        error "Unknown genome: ${params.genome}. Available genomes: ${genome_registry.keySet().join(', ')}"
    }
    if (!genome_cfg.txdb_pkg || !genome_cfg.org_db) {
        error "Genome ${params.genome} must define txdb_pkg and org_db for atac_chipseeker"
    }

    VALIDATE_CHIPSEEKER_METADATA(
        Channel.value('chipseeker'),
        Channel.value(file(params.chipseeker_peak_metadata)),
        Channel.value('sample,condition,peaks_bed'),
        Channel.value('peaks_bed'),
        Channel.value(''),
        Channel.value('sample,condition'),
        Channel.value('peaks_bed=.bed|.narrowPeak'),
        Channel.value(params.genome),
        Channel.value(genome_registry.keySet().join(',')),
        Channel.value(''),
        Channel.value(''),
        Channel.value(launchDir.toString())
    )

    ch_peaks = VALIDATE_CHIPSEEKER_METADATA.out.validated
        .map { tool, metadata, report -> metadata }
        .splitCsv(header: true)
        .map { row ->
            tuple(
                [ id: row.sample, condition: row.condition, comparison_group: row.comparison_group ?: '' ],
                file(row.peaks_bed)
            )
        }

    CHIPSEEKER_ANNOTATE_ENRICH(
        ch_peaks,
        Channel.value(genome_cfg.txdb_pkg),
        Channel.value(genome_cfg.org_db)
    )

    emit:
    annotation_csv = CHIPSEEKER_ANNOTATE_ENRICH.out.annotation_csv
    go_csv = CHIPSEEKER_ANNOTATE_ENRICH.out.go_csv
    kegg_csv = CHIPSEEKER_ANNOTATE_ENRICH.out.kegg_csv
}
