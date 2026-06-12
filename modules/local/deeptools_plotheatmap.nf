process DT_PLOTHEATMAP {
    tag "${meta.id}"
    label 'deeptools'
    publishDir "${params.downstream_outdir}/deeptools/plots", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(matrix)

    output:
    tuple val(meta), path("${meta.id}.heatmap.pdf"), emit: heatmap
    path "versions.yml", emit: versions

    script:
    def kmeans = params.deeptools_kmeans ? "--kmeans ${params.deeptools_kmeans}" : ''
    """
    plotHeatmap \
        --matrixFile ${matrix} \
        --outFileName ${meta.id}.heatmap.pdf \
        ${kmeans}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        deeptools: \$(deeptools --version 2>&1 | sed 's/deepTools //')
    END_VERSIONS
    """
}
