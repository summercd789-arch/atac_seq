process BEDTOOLS_DIFF_OCCUPANCY {
    tag "${condition_a}_vs_${condition_b}"
    label 'bedtools'
    publishDir "${params.downstream_outdir}/nucleoatac/diff_occupancy", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(condition_a), path(bedgraph_a_list)
    tuple val(condition_b), path(bedgraph_b_list)

    output:
    tuple val("${condition_a}_vs_${condition_b}"), path("${condition_a}_vs_${condition_b}.diff_occ.bed"), emit: diff_bed
    path "versions.yml", emit: versions

    script:
    """
    cat ${bedgraph_a_list.join(' ')} > ${condition_a}.pooled.bedgraph
    cat ${bedgraph_b_list.join(' ')} > ${condition_b}.pooled.bedgraph

    bedtools unionbedg \
        -i ${condition_a}.pooled.bedgraph ${condition_b}.pooled.bedgraph \
        -header \
        -names ${condition_a} ${condition_b} \
    | awk 'NR==1 {print \$0"\\tdiff"} NR>1 {print \$0"\\t"\$4-\$5}' \
    | awk '\$6 != 0' \
    > ${condition_a}_vs_${condition_b}.diff_occ.bed

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bedtools: \$(bedtools --version 2>&1 | cut -d' ' -f2)
    END_VERSIONS
    """
}
