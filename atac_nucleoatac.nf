nextflow.enable.dsl = 2

include { VALIDATE_ATAC_TOOL_METADATA as VALIDATE_NUCLEOATAC_METADATA } from './modules/local/validate_atac_tool_metadata'
include { NUCLEOATAC_RUN } from './modules/local/nucleoatac_run'

workflow ATAC_NUCLEOATAC {
    main:
    if (!params.nucleoatac_metadata) {
        error "Missing required parameter: --nucleoatac_metadata"
    }
    if (!params.genome) {
        error "Missing required parameter: --genome"
    }

    def genome_registry = params.genomes ?: [:]
    def genome_cfg = genome_registry[params.genome]
    if (genome_cfg == null) {
        error "Unknown genome: ${params.genome}. Available genomes: ${genome_registry.keySet().join(', ')}"
    }
    if (!genome_cfg.fasta || !genome_cfg.fai) {
        error "Genome ${params.genome} must define fasta and fai for atac_nucleoatac"
    }

    VALIDATE_NUCLEOATAC_METADATA(
        Channel.value('nucleoatac'),
        Channel.value(file(params.nucleoatac_metadata)),
        Channel.value('sample,condition,replicate,bam,bai,peaks_bed'),
        Channel.value('bam,bai,peaks_bed'),
        Channel.value(''),
        Channel.value('sample,condition,replicate'),
        Channel.value('bam=.bam|.cram;bai=.bai|.crai;peaks_bed=.bed|.narrowPeak'),
        Channel.value(params.genome),
        Channel.value(genome_registry.keySet().join(',')),
        Channel.value(''),
        Channel.value(''),
        Channel.value(launchDir.toString())
    )

    ch_samples = VALIDATE_NUCLEOATAC_METADATA.out.validated
        .map { tool, metadata, report -> metadata }
        .splitCsv(header: true)
        .map { row ->
            tuple(
                [ id: row.sample, condition: row.condition, replicate: row.replicate ],
                file(row.bam),
                file(row.bai),
                file(row.peaks_bed)
            )
        }

    NUCLEOATAC_RUN(
        ch_samples,
        Channel.value(file(genome_cfg.fasta)),
        Channel.value(file(genome_cfg.fai))
    )

    emit:
    occ_bedgraph = NUCLEOATAC_RUN.out.occ_bedgraph
    nucmap_bed = NUCLEOATAC_RUN.out.nucmap_bed
    log = NUCLEOATAC_RUN.out.log
}
