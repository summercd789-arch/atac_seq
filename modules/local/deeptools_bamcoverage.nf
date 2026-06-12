process DT_BAMCOVERAGE {
    tag "${meta.id}"
    label 'deeptools'
    publishDir "${params.downstream_outdir}/deeptools/bigwig", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(bam), path(bai)
    val effective_genome_size
    val blacklist

    output:
    tuple val(meta), path("${meta.id}.normalized.bw"), emit: bigwig
    path "versions.yml", emit: versions

    script:
    def normalization = params.deeptools_normalization ?: 'RPGC'
    def bin_size = params.deeptools_bin_size ?: 50
    def blacklist_arg = blacklist ? "--blackListFileName ${blacklist}" : ''
    def eff_arg = normalization == 'RPGC' ? "--effectiveGenomeSize ${effective_genome_size}" : ''
    """
    bamCoverage \
        --bam ${bam} \
        --outFileName ${meta.id}.normalized.bw \
        --outFileFormat bigwig \
        --normalizeUsing ${normalization} \
        --binSize ${bin_size} \
        --numberOfProcessors ${task.cpus} \
        ${eff_arg} \
        ${blacklist_arg}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        deeptools: \$(deeptools --version 2>&1 | sed 's/deepTools //')
    END_VERSIONS
    """
}
