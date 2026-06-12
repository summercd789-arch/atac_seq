nextflow.enable.dsl = 2

include { VALIDATE_ATAC_TOOL_METADATA as VALIDATE_DEEPTOOLS_METADATA } from './modules/local/validate_atac_tool_metadata'
include { DT_BAMCOVERAGE } from './modules/local/deeptools_bamcoverage'
include { DT_MULTIBAMSUMMARY } from './modules/local/deeptools_multibamsummary'
include { DT_COMPUTEMATRIX } from './modules/local/deeptools_computematrix'
include { DT_PLOTHEATMAP } from './modules/local/deeptools_plotheatmap'
include { DT_PLOTPROFILE } from './modules/local/deeptools_plotprofile'

workflow ATAC_DEEPTOOLS {
    main:
    if (!params.deeptools_metadata) {
        error "Missing required parameter: --deeptools_metadata"
    }
    if (!params.genome) {
        error "Missing required parameter: --genome"
    }

    def genome_registry = params.genomes ?: [:]
    def genome_cfg = genome_registry[params.genome]
    if (genome_cfg == null) {
        error "Unknown genome: ${params.genome}. Available genomes: ${genome_registry.keySet().join(', ')}"
    }

    def regions_path = params.deeptools_regions ?: genome_cfg.gene_bed
    if (!regions_path) {
        error "Missing --deeptools_regions and genome ${params.genome} does not define gene_bed"
    }
    if (!genome_cfg.effective_genome_size) {
        error "Genome ${params.genome} must define effective_genome_size for atac_deeptools"
    }

    VALIDATE_DEEPTOOLS_METADATA(
        Channel.value('deeptools'),
        Channel.value(file(params.deeptools_metadata)),
        Channel.value('sample,condition,replicate,bam,bai'),
        Channel.value('bam,bai'),
        Channel.value('bigwig'),
        Channel.value('sample,condition,replicate'),
        Channel.value('bam=.bam|.cram;bai=.bai|.crai;bigwig=.bw|.bigWig'),
        Channel.value(params.genome),
        Channel.value(genome_registry.keySet().join(',')),
        Channel.value(''),
        Channel.value(''),
        Channel.value(launchDir.toString())
    )

    ch_rows = VALIDATE_DEEPTOOLS_METADATA.out.validated
        .map { tool, metadata, report -> metadata }
        .splitCsv(header: true)
        .map { row ->
            def label = row.label ?: row.sample
            def bigwig = row.bigwig ? row.bigwig.trim() : ''
            tuple(
                [ id: row.sample, condition: row.condition, replicate: row.replicate, label: label ],
                file(row.bam),
                file(row.bai),
                bigwig,
                label
            )
        }

    ch_needs_bigwig = ch_rows
        .filter { !it[3] }
        .map { meta, bam, bai, bigwig, label -> tuple(meta, bam, bai) }

    ch_existing_bigwigs = ch_rows
        .filter { it[3] }
        .map { meta, bam, bai, bigwig, label -> tuple(meta, file(bigwig), label) }

    DT_BAMCOVERAGE(
        ch_needs_bigwig,
        Channel.value(genome_cfg.effective_genome_size),
        Channel.value(genome_cfg.blacklist ?: '')
    )

    ch_generated_bigwigs = DT_BAMCOVERAGE.out.bigwig
        .map { meta, bigwig -> tuple(meta, bigwig, meta.label ?: meta.id) }

    ch_bigwig_list = ch_existing_bigwigs
        .mix(ch_generated_bigwigs)
        .toSortedList { a, b -> a[0].id <=> b[0].id }
        .map { rows ->
            tuple(
                [ id: 'atac_deeptools' ],
                rows.collect { it[1] },
                rows.collect { it[2] }
            )
        }

    ch_bam_list = ch_rows
        .toSortedList { a, b -> a[0].id <=> b[0].id }
        .map { rows ->
            tuple(
                [ id: 'atac_deeptools' ],
                rows.collect { it[1] },
                rows.collect { it[4] }
            )
        }

    DT_MULTIBAMSUMMARY(ch_bam_list)
    DT_COMPUTEMATRIX(ch_bigwig_list, Channel.value(file(regions_path)))
    DT_PLOTHEATMAP(DT_COMPUTEMATRIX.out.matrix)
    DT_PLOTPROFILE(DT_COMPUTEMATRIX.out.matrix)

    emit:
    bigwig = DT_BAMCOVERAGE.out.bigwig
    multibamsummary = DT_MULTIBAMSUMMARY.out.results
    matrix = DT_COMPUTEMATRIX.out.matrix
    heatmap = DT_PLOTHEATMAP.out.heatmap
    profile = DT_PLOTPROFILE.out.profile
}
