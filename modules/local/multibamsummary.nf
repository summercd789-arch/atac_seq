/*
 * =============================================================================
 * [方案B] 本地模块: MULTIBAMSUMMARY
 * =============================================================================
 * 全局 BAM 相关性分析 — deepTools multiBamSummary 本地封装。
 *
 * 备选方案说明:
 *   方案A (推荐): nf-core modules install deeptools/multibamsummary
 *                 → 使用 modules/nf-core/deeptools/multibamsummary/main.nf
 *   方案B (兜底): 本文件
 *                 → 直接通过 include 导入使用
 *
 * deepTools >= 3.5 要求。
 * 容器: quay.io/biocontainers/deeptools:3.5.5--pyhdfd78af_0
 * =============================================================================
 */

process MULTIBAMSUMMARY {
    tag "${meta.id}"
    label 'process_medium'
    container 'quay.io/biocontainers/deeptools:3.5.1--py_0'

    input:
    tuple val(meta), path(bam)

    output:
    tuple val(meta), path("${meta.id}.npz"),                       emit: results
    tuple val(meta), path("${meta.id}.raw_counts.tsv"),            emit: raw_counts
    path "versions.yml",                                            emit: versions

    when:
    !task.ext.when || task.ext.when

    script:
    def binsize = task.ext.args?.contains('--binSize') ? '' : "--binSize ${params.dt_binsize}"
    def threads = task.ext.args?.contains('--numberOfProcessors') ? '' : "--numberOfProcessors ${task.cpus}"
    """
    multiBamSummary bins \
        --bamfiles ${bam} \
        ${binsize} \
        ${threads} \
        ${task.ext.args ?: ''} \
        --outFileName ${meta.id}.npz \
        --outRawCounts ${meta.id}.raw_counts.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        deeptools: \$(deeptools --version 2>&1 | sed 's/deepTools //')
    END_VERSIONS
    """
}
