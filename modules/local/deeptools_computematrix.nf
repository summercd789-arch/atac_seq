process DT_COMPUTEMATRIX {
    tag "${meta.id}"
    label 'deeptools'
    publishDir "${params.downstream_outdir}/deeptools/matrix", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(bigwigs), val(labels)
    path regions

    output:
    tuple val(meta), path("${meta.id}.matrix.gz"), emit: matrix
    path "versions.yml", emit: versions

    script:
    def reference_point = params.deeptools_reference_point ?: 'center'
    def before = params.deeptools_before_region ?: 3000
    def after = params.deeptools_after_region ?: 3000
    """
    computeMatrix reference-point \
        --referencePoint ${reference_point} \
        --beforeRegionStartLength ${before} \
        --afterRegionStartLength ${after} \
        --regionsFileName ${regions} \
        --scoreFileName ${bigwigs.join(' ')} \
        --samplesLabel ${labels.join(' ')} \
        --numberOfProcessors ${task.cpus} \
        --outFileName ${meta.id}.matrix.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        deeptools: \$(deeptools --version 2>&1 | sed 's/deepTools //')
    END_VERSIONS
    """
}
