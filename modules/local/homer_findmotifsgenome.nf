process HOMER_FINDMOTIFSGENOME {
    tag "${meta.id}"
    label 'homer'
    publishDir { "${params.downstream_outdir}/homer_motif/${meta.id}" }, mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(peaks_bed), val(background_bed)
    val homer_genome

    output:
    tuple val(meta), path("${meta.id}_homer_motifs"), emit: motif_dir
    tuple val(meta), path("${meta.id}_homer_motifs/knownResults.html"), emit: known_html
    tuple val(meta), path("${meta.id}_homer_motifs/homerMotifs.all.motifs"), emit: all_motifs
    path "versions.yml", emit: versions

    script:
    def size = params.homer_size ?: 200
    def mask = params.homer_mask ? '-mask' : ''
    def motif_len = params.homer_len ? "-len ${params.homer_len}" : ''
    def motif_count = params.homer_motif_count ? "-S ${params.homer_motif_count}" : ''
    def bg = background_bed ? "-bg ${background_bed}" : ''
    """
    findMotifsGenome.pl \
        ${peaks_bed} \
        ${homer_genome} \
        ${meta.id}_homer_motifs \
        -size ${size} \
        ${mask} \
        ${motif_len} \
        ${motif_count} \
        ${bg} \
        -p ${task.cpus}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        homer: \$(findMotifsGenome.pl --version 2>&1 || echo '4.11')
    END_VERSIONS
    """
}
