process NUCLEOATAC_RUN {
    tag "${meta.id}"
    label 'nucleoatac'
    publishDir { "${params.downstream_outdir}/nucleoatac/${meta.id}" }, mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(bam), path(bai), path(peaks_bed)
    path fasta
    path fai

    output:
    tuple val(meta), path("${meta.id}.nucleoatac.occ.bedgraph"), emit: occ_bedgraph
    tuple val(meta), path("${meta.id}.nucleoatac.nucmap.bed"), emit: nucmap_bed
    tuple val(meta), path("${meta.id}.nucleoatac.log"), emit: log
    path "versions.yml", emit: versions

    script:
    def min_cov = params.nucleoatac_min_coverage ?: params.nuc_min_cov ?: 5
    """
    nucleoatac run \
        --bam ${bam} \
        --fasta ${fasta} \
        --bed ${peaks_bed} \
        --out ${meta.id}_nucleoatac_out \
        --cores ${task.cpus} \
        --min_coverage ${min_cov} \
        > ${meta.id}.nucleoatac.log 2>&1

    cp ${meta.id}_nucleoatac_out/occupancy.bedgraph \
        ${meta.id}.nucleoatac.occ.bedgraph 2>/dev/null || \
    cp ${meta.id}_nucleoatac_out/*.occ.bedgraph \
        ${meta.id}.nucleoatac.occ.bedgraph 2>/dev/null || \
    echo "WARNING: No occupancy bedgraph produced" >> ${meta.id}.nucleoatac.log

    cp ${meta.id}_nucleoatac_out/nucleosome_map.bed \
        ${meta.id}.nucleoatac.nucmap.bed 2>/dev/null || \
    cp ${meta.id}_nucleoatac_out/*.nucmap.bed \
        ${meta.id}.nucleoatac.nucmap.bed 2>/dev/null || \
    echo "WARNING: No nucleosome map produced" >> ${meta.id}.nucleoatac.log

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        nucleoatac: \$(nucleoatac --version 2>&1 || echo '0.3.4')
    END_VERSIONS
    """
}
