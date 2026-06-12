process DT_PLOTPROFILE {
    tag "${meta.id}"
    label 'deeptools'
    publishDir "${params.downstream_outdir}/deeptools/plots", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(matrix)

    output:
    tuple val(meta), path("${meta.id}.profile.pdf"), emit: profile
    path "versions.yml", emit: versions

    script:
    """
    plotProfile \
        --matrixFile ${matrix} \
        --outFileName ${meta.id}.profile.pdf

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        deeptools: \$(deeptools --version 2>&1 | sed 's/deepTools //')
    END_VERSIONS
    """
}
