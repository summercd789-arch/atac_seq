/*
 * =============================================================================
 * [方案B] 本地模块: FINDMOTIFSGENOME
 * =============================================================================
 * HOMER Motif 富集发现 — findMotifsGenome.pl 本地封装。
 *
 * 备选方案说明:
 *   方案A (推荐): nf-core modules install homer/findmotifsgenome
 *                 → 使用 modules/nf-core/homer/findmotifsgenome/main.nf
 *   方案B (兜底): 本文件
 *                 → 直接通过 include 导入使用
 *
 * 需要预装 HOMER 参考数据库:
 *   perl configureHomer.pl -install <genome>
 *
 * 容器: quay.io/biocontainers/homer:4.11--pl5321h1b792b2_7
 * =============================================================================
 */

process FINDMOTIFSGENOME {
    tag "${meta.id}"
    label 'process_homer'
    container 'homer-4.11--pl526hc9558a2_3.img'
    // containerOptions 由 up_custom.config 的 withName:FINDMOTIFSGENOME 动态设置
    // → --bind <genomes[genome].homer_data>:/usr/local/share/homer/data

    input:
    tuple val(meta), path(peaks_bed)
    path fasta
    val homer_db

    output:
    path "${meta.id}_homer_motifs",                             emit: motif_dir
    path "${meta.id}_homer_motifs/knownResults.html",           emit: known_html
    path "${meta.id}_homer_motifs/homerMotifs.all.motifs",      emit: all_motifs
    path "versions.yml",                                         emit: versions

    when:
    !task.ext.when || task.ext.when

    script:
    def size  = params.homer_size ?: 200
    def mask  = params.homer_mask ? '-mask' : ''
    // config.txt + data 已通过 containerOptions 绑定到 /usr/local/share/homer
    // HOMER 不遵循 $HOMER 环境变量, 始终从安装目录读取配置
    """
    findMotifsGenome.pl \
        ${peaks_bed} \
        ${homer_db} \
        ${meta.id}_homer_motifs \
        -size ${size} \
        ${mask} \
        -p ${task.cpus} \
        ${task.ext.args ?: ''}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        homer: \$(findMotifsGenome.pl --version 2>&1 || echo '4.11')
    END_VERSIONS
    """
}
