nextflow.enable.dsl = 2

include { VALIDATE_ATAC_TOOL_METADATA as VALIDATE_HOMER_METADATA } from './modules/local/validate_atac_tool_metadata'
include { HOMER_FINDMOTIFSGENOME } from './modules/local/homer_findmotifsgenome'

workflow ATAC_HOMER_MOTIF {
    main:
    if (!params.homer_peak_metadata) {
        error "Missing required parameter: --homer_peak_metadata"
    }
    if (!params.genome) {
        error "Missing required parameter: --genome"
    }

    def genome_registry = params.genomes ?: [:]
    def genome_cfg = genome_registry[params.genome]
    if (genome_cfg == null) {
        error "Unknown genome: ${params.genome}. Available genomes: ${genome_registry.keySet().join(', ')}"
    }
    if (!genome_cfg.homer_genome || !genome_cfg.homer_root) {
        error "Genome ${params.genome} must define homer_genome and homer_root for atac_homer_motif"
    }
    def homer_db_dir = file("${genome_cfg.homer_root}/data/genomes/${genome_cfg.homer_genome}")
    if (!homer_db_dir.exists()) {
        error "HOMER genome database does not exist: ${homer_db_dir}"
    }

    VALIDATE_HOMER_METADATA(
        Channel.value('homer_motif'),
        Channel.value(file(params.homer_peak_metadata)),
        Channel.value('sample,condition,peaks_bed'),
        Channel.value('peaks_bed'),
        Channel.value('background_bed'),
        Channel.value('sample,condition'),
        Channel.value('peaks_bed=.bed|.narrowPeak;background_bed=.bed|.narrowPeak'),
        Channel.value(params.genome),
        Channel.value(genome_registry.keySet().join(',')),
        Channel.value(''),
        Channel.value(''),
        Channel.value(launchDir.toString())
    )

    ch_peaks = VALIDATE_HOMER_METADATA.out.validated
        .map { tool, metadata, report -> metadata }
        .splitCsv(header: true)
        .map { row ->
            tuple(
                [ id: row.sample, condition: row.condition ],
                file(row.peaks_bed),
                row.background_bed ?: ''
            )
        }

    HOMER_FINDMOTIFSGENOME(ch_peaks, Channel.value(genome_cfg.homer_genome))

    emit:
    motif_dir = HOMER_FINDMOTIFSGENOME.out.motif_dir
    known_html = HOMER_FINDMOTIFSGENOME.out.known_html
}
