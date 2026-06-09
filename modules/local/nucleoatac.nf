/*
 * =============================================================================
 * 自定义隔离模块: NUCLEOATAC_RUN
 * =============================================================================
 * NucleoATAC 核小体占位预测 — Python 2.7 遗留环境完全隔离。
 *
 * Singularity 镜像已预置于服务器本地路径:
 *   /data-nfs/nextflow/containers/nucleoatac_0.3.4.sif
 *
 * nextflow.config 中通过 withName: NUCLEOATAC_RUN 显式绑定该容器,
 * Nextflow 引擎自动完成环境沙箱隔离, 严禁污染宿主机或其它模块的 Python 环境。
 * =============================================================================
 */

process NUCLEOATAC_RUN {
    tag "${meta.id}"
    label 'process_nucleoatac'

    input:
    tuple val(meta), path(bam), path(bai)
    path fasta
    path peaks_bed

    output:
    tuple val(meta), path("${meta.id}.nucleoatac.occ.bedgraph"), emit: occ_bedgraph
    tuple val(meta), path("${meta.id}.nucleoatac.nucmap.bed"),   emit: nucmap_bed
    path "${meta.id}.nucleoatac.log",                             emit: log
    path "versions.yml",                                          emit: versions

    when:
    !task.ext.when || task.ext.when

    script:
    def min_cov = params.nuc_min_cov ?: 5
    """
    # NucleoATAC 严格依赖 Python 2.7 环境 — 容器已完整提供
    nucleoatac run \
        --bam ${bam} \
        --fasta ${fasta} \
        --bed ${peaks_bed} \
        --out ${meta.id}_nucleoatac_out \
        --cores ${task.cpus} \
        --min_coverage ${min_cov} \
        > ${meta.id}.nucleoatac.log 2>&1

    # 标准化输出文件路径, 便于下游 Channel 消费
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
