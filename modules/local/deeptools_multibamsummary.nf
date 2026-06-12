process DT_MULTIBAMSUMMARY {
    tag "${meta.id}"
    label 'deeptools'
    publishDir "${params.downstream_outdir}/deeptools/multiBamSummary", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(bams), val(labels)

    output:
    tuple val(meta), path("${meta.id}.npz"), emit: results
    tuple val(meta), path("${meta.id}.raw_counts.tsv"), emit: raw_counts
    path "versions.yml", emit: versions

    script:
    def bin_size = params.deeptools_bin_size ?: 50
    """
    multiBamSummary bins \
        --bamfiles ${bams.join(' ')} \
        --labels ${labels.join(' ')} \
        --binSize ${bin_size} \
        --numberOfProcessors ${task.cpus} \
        --outFileName ${meta.id}.npz \
        --outRawCounts ${meta.id}.raw_counts.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        deeptools: \$(deeptools --version 2>&1 | sed 's/deepTools //')
    END_VERSIONS
    """
}
