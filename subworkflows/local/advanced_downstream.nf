/*
 * =============================================================================
 * ATAC_ADVANCED_DOWNSTREAM — 下游高级分析子工作流 (精简版)
 * =============================================================================
 *
 * 四分支:
 *   A) 核小体动态     NUCLEOATAC_RUN + BEDTOOLS_DIFF_OCCUPANCY
 *   B) 全局可及性     MULTIBAMSUMMARY (PCA / correlation)
 *   C) Motif 挖掘     FINDMOTIFSGENOME
 *   D) 功能富集       CHIPSEEKER_ANNOTATE_ENRICH (GO/KEGG)
 *
 * 不包含 deepTools 可视化 (plotHeatmap/plotProfile/computeMatrix),
 * 这些已在上游 nf-core/atacseq 中完成。
 */

// ── 唯一自定义模块 ──
include { NUCLEOATAC_RUN             } from '../../modules/local/nucleoatac'

// ── 本地模块 (方案B) ──
include { MULTIBAMSUMMARY            } from '../../modules/local/multibamsummary'
include { FINDMOTIFSGENOME           } from '../../modules/local/findmotifsgenome'
include { BEDTOOLS_DIFF_OCCUPANCY    } from '../../modules/local/bedtools_diff_occupancy'
include { CHIPSEEKER_ANNOTATE_ENRICH } from '../../modules/local/chipseeker_annotate_enrich'

// ── MultiQC (精简版, 单输入) ──


workflow ATAC_ADVANCED_DOWNSTREAM {

    take:
    ch_bam_bai           // [ meta, bam, bai ]
    ch_fastq             // [ meta, [r1, r2] ]   (reserved)
    ch_consensus_peaks   // [ meta, bed ]
    ch_genome_fasta      // Value: path
    ch_txdb_pkg          // Value: String
    ch_org_db            // Value: String
    ch_homer_db          // Value: String

    main:

    // ═══════════════════════════════════════════════════════════════════════
    // 分支 A: 核小体动态分析
    // ═══════════════════════════════════════════════════════════════════════
    NUCLEOATAC_RUN(
        ch_bam_bai,
        ch_genome_fasta,
        ch_consensus_peaks.map { meta, bed -> bed }.first()
    )

    NUCLEOATAC_RUN.out.occ_bedgraph
        .map { meta, bg -> [ meta.condition ?: 'default', bg ] }
        .groupTuple(by: 0)
        .set { ch_occ_by_condition }

    ch_occ_by_condition
        .combine(ch_occ_by_condition)
        .filter { a, b -> a[0] < b[0] }
        .multiMap { a, b ->
            cond_a: [ a[0], a[1] ]
            cond_b: [ b[0], b[1] ]
        }
        .set { ch_diff_inputs }

    BEDTOOLS_DIFF_OCCUPANCY(
        ch_diff_inputs.cond_a,
        ch_diff_inputs.cond_b
    )

    // ═══════════════════════════════════════════════════════════════════════
    // 分支 B: 全局 BAM 相关性 (PCA)  — collect 所有 BAM 到一个任务
    // ═══════════════════════════════════════════════════════════════════════
    MULTIBAMSUMMARY(
        ch_bam_bai.map { meta, bam, bai -> bam }
            .collect()
            .map { bams -> [ [id: 'all_samples'], bams ] }
    )

    // ═══════════════════════════════════════════════════════════════════════
    // 分支 C: Motif 挖掘
    // ═══════════════════════════════════════════════════════════════════════
    FINDMOTIFSGENOME(
        ch_consensus_peaks,
        ch_genome_fasta,
        ch_homer_db
    )

    // ═══════════════════════════════════════════════════════════════════════
    // 分支 D: 功能富集
    // ═══════════════════════════════════════════════════════════════════════
    CHIPSEEKER_ANNOTATE_ENRICH(
        ch_txdb_pkg,
        ch_org_db,
        ch_consensus_peaks,
        ch_genome_fasta
    )

    // ═══════════════════════════════════════════════════════════════════════
    // MultiQC 汇总
    // ═══════════════════════════════════════════════════════════════════════
    ch_multiqc_files = Channel.empty()
        .mix(NUCLEOATAC_RUN.out.occ_bedgraph.map{ it[1] })
        .mix(NUCLEOATAC_RUN.out.nucmap_bed.map{ it[1] })
        .mix(BEDTOOLS_DIFF_OCCUPANCY.out.diff_bed.map{ it[1] })
        .mix(MULTIBAMSUMMARY.out.results.map{ it[1] })
        .mix(FINDMOTIFSGENOME.out.motif_dir)
        .mix(CHIPSEEKER_ANNOTATE_ENRICH.out.annotation_csv.map{ it[1] })
        .mix(CHIPSEEKER_ANNOTATE_ENRICH.out.go_csv.map{ it[1] })
        .mix(CHIPSEEKER_ANNOTATE_ENRICH.out.kegg_csv.map{ it[1] })
        .mix(CHIPSEEKER_ANNOTATE_ENRICH.out.mqc_go_tsv.map{ it[1] })
        .mix(CHIPSEEKER_ANNOTATE_ENRICH.out.mqc_kegg_tsv.map{ it[1] })
        .collect()

    MULTIQC_DOWNSTREAM(ch_multiqc_files)

    emit:
    nucleoatac_occ        = NUCLEOATAC_RUN.out.occ_bedgraph
    nucleoatac_nucmap     = NUCLEOATAC_RUN.out.nucmap_bed
    diff_occupancy        = BEDTOOLS_DIFF_OCCUPANCY.out.diff_bed
    bam_correlation       = MULTIBAMSUMMARY.out.results
    homer_motif_dir       = FINDMOTIFSGENOME.out.motif_dir
    homer_known_html      = FINDMOTIFSGENOME.out.known_html
    peak_annotation       = CHIPSEEKER_ANNOTATE_ENRICH.out.annotation_csv
    go_enrichment         = CHIPSEEKER_ANNOTATE_ENRICH.out.go_csv
    kegg_enrichment       = CHIPSEEKER_ANNOTATE_ENRICH.out.kegg_csv
    multiqc_report        = MULTIQC_DOWNSTREAM.out.report
}

// ============================================================================
// 内联 MultiQC (单输入, 避免 nf-core 37 输入限制)
// ============================================================================
process MULTIQC_DOWNSTREAM {
    label 'process_medium'
    container 'quay.io/biocontainers/multiqc:1.14--pyhdfd78af_0'

    input:
    path all_files

    output:
    path "multiqc_report.html", emit: report
    path "multiqc_data",       emit: data
    path "versions.yml",       emit: versions

    script:
    """
    multiqc -f -o . ${all_files.join(' ')}
    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        multiqc: \$(multiqc --version 2>&1 | sed 's/multiqc, version //')
    END_VERSIONS
    """
}
