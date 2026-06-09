/*
 * =============================================================================
 * [方案B] 本地模块: BEDTOOLS_DIFF_OCCUPANCY
 * =============================================================================
 * 组间差异核小体占位比较 — 基于 bedtools unionbedg + awk。
 *
 * 用途: 对比两个条件组的 NucleoATAC bedgraph 输出,
 *       提取存在核小体占位差异的基因组区域。
 *
 * 输入:  两组 bedgraph 文件列表 (已按 condition 分组)
 * 输出:  BED 格式差异区域 (第6列为 occupancy difference)
 *
 * 容器:  quay.io/biocontainers/bedtools:2.31.0--hf5e1c6e_2
 * =============================================================================
 */

process BEDTOOLS_DIFF_OCCUPANCY {
    tag "${condition_a}_vs_${condition_b}"
    label 'process_low'
    container 'quay.io/biocontainers/bedtools:2.31.1--hf5e1c6e_0'

    input:
    tuple val(condition_a), path(bedgraph_a_list)
    tuple val(condition_b), path(bedgraph_b_list)

    output:
    tuple val("${condition_a}_vs_${condition_b}"), path("${condition_a}_vs_${condition_b}.diff_occ.bed"), emit: diff_bed
    path "versions.yml", emit: versions

    when:
    !task.ext.when || task.ext.when

    script:
    """
    # 步骤 1: 合并组内所有样本的 bedgraph
    cat ${bedgraph_a_list.join(' ')} > ${condition_a}.pooled.bedgraph
    cat ${bedgraph_b_list.join(' ')} > ${condition_b}.pooled.bedgraph

    # 步骤 2: bedtools unionbedg — 按区间并集对齐两组信号
    # 步骤 3: awk 计算差异, 过滤无差异行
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
