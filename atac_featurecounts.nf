nextflow.enable.dsl = 2

include { VALIDATE_ATAC_TOOL_METADATA as VALIDATE_FEATURECOUNTS_METADATA } from './modules/local/validate_atac_tool_metadata'
include { BED_TO_SAF } from './modules/local/bed_to_saf'
include { SUBREAD_FEATURECOUNTS } from './modules/local/subread_featurecounts'

workflow ATAC_FEATURECOUNTS {
    main:
    if (!params.featurecounts_metadata) {
        error "Missing required parameter: --featurecounts_metadata"
    }

    def genome_registry = params.genomes ?: [:]
    def genome_cfg = params.genome ? genome_registry[params.genome] : null
    def annotation_path = params.featurecounts_annotation ?: genome_cfg?.gtf
    if (!annotation_path) {
        error "Missing --featurecounts_annotation and genome ${params.genome} does not define gtf"
    }

    def annotation_name = annotation_path.toString().toLowerCase()
    def is_bed = annotation_name.endsWith('.bed') || annotation_name.endsWith('.narrowpeak')
    def is_saf = annotation_name.endsWith('.saf')
    def is_gtf = annotation_name.endsWith('.gtf') || annotation_name.endsWith('.gff') || annotation_name.endsWith('.gff3')
    if (!is_bed && !is_saf && !is_gtf) {
        error "Unsupported featurecounts_annotation suffix: ${annotation_path}. Supported: .saf, .bed, .narrowPeak, .gtf, .gff, .gff3"
    }

    VALIDATE_FEATURECOUNTS_METADATA(
        Channel.value('featurecounts'),
        Channel.value(file(params.featurecounts_metadata)),
        Channel.value('sample,condition,replicate,bam,bai'),
        Channel.value('bam,bai'),
        Channel.value(''),
        Channel.value('sample,condition,replicate'),
        Channel.value('bam=.bam|.cram;bai=.bai|.crai'),
        Channel.value(params.genome ?: ''),
        Channel.value(genome_registry.keySet().join(',')),
        Channel.value(annotation_path.toString()),
        Channel.value('.saf,.bed,.narrowPeak,.gtf,.gff,.gff3'),
        Channel.value(launchDir.toString())
    )

    ch_rows = VALIDATE_FEATURECOUNTS_METADATA.out.validated
        .map { tool, metadata, report -> metadata }
        .splitCsv(header: true)
        .map { row ->
            tuple(
                [ id: row.sample, condition: row.condition, replicate: row.replicate ],
                file(row.bam),
                file(row.bai),
                row.paired_end ?: 'true'
            )
        }

    ch_bam_list = ch_rows
        .toSortedList { a, b -> a[0].id <=> b[0].id }
        .map { rows ->
            tuple(
                [ id: 'consensus_peaks' ],
                rows.collect { it[1] },
                rows.collect { it[0].id },
                rows.collect { it[3] }
            )
        }

    if (is_bed) {
        BED_TO_SAF(Channel.value(tuple([ id: 'consensus_peaks' ], file(annotation_path))))
        SUBREAD_FEATURECOUNTS(ch_bam_list, BED_TO_SAF.out.saf.map { meta, saf -> saf }, Channel.value('SAF'))
    } else {
        def annotation_format = is_saf ? 'SAF' : 'GTF'
        SUBREAD_FEATURECOUNTS(ch_bam_list, Channel.value(file(annotation_path)), Channel.value(annotation_format))
    }

    emit:
    counts = SUBREAD_FEATURECOUNTS.out.counts
    summary = SUBREAD_FEATURECOUNTS.out.summary
    matrix = SUBREAD_FEATURECOUNTS.out.matrix
}
