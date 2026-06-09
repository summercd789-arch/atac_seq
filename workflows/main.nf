/*
 * =============================================================================
 * main.nf — ATAC_ADVANCED_DOWNSTREAM (下游独立运行)
 * =============================================================================
 * 运行:
 *   nextflow run main.nf -c up_custom.config --genome <key> \
 *       --bam_dir <path> --consensus_peaks <path>
 *
 * 示例:
 *   nextflow run main.nf -c up_custom.config --genome hg38 \
 *       --bam_dir results_advanced/bowtie2/merged_library \
 *       --consensus_peaks results_advanced/bowtie2/merged_library/macs2/broad_peak/consensus/consensus_peaks.mLb.clN.bed
 *
 *   nextflow run main.nf -c up_custom.config --genome sacCer3 \
 *       --bam_dir results/bwa/merged_library \
 *       --consensus_peaks results/bwa/merged_library/macs2/broad_peak/consensus/consensus_peaks.mLb.clN.bed
 *
 * 基因组注册表:
 *   所有参考基因组资产定义在 up_custom.config 的 params.genomes 中。
 *   params.genome → params.genomes[params.genome] → params.fasta / homer_db / txdb_pkg / org_db
 *   新增物种只需在注册表中追加条目, main.nf 无需任何修改。
 * =============================================================================
 */

nextflow.enable.dsl = 2

include { ATAC_ADVANCED_DOWNSTREAM } from '../subworkflows/local/advanced_downstream'

// Genome assets are resolved by up_custom.config at config-parse time:
//   params.genome → params.genomes[params.genome] → params.fasta / homer_db / txdb_pkg / org_db
// No hardcoded GENOME_MAP here — the registry is the single source of truth.
ch_genome_fasta = Channel.value(file(params.fasta))
ch_txdb_pkg     = Channel.value(params.txdb_pkg)
ch_org_db       = Channel.value(params.org_db)
ch_homer_db     = Channel.value(params.homer_db)

workflow {
    // BAM + index. 从文件名提取 condition: GM12878_STD / GM12878_OMNI
    Channel
        .fromFilePairs("${params.bam_dir}/*.bam", flat: true)
        .map { sid, bam_list ->
            def bam = bam_list[0]
            def cond = (sid =~ /(.+)_REP\d+/)[0][1]   // GM12878_STD_REP2 → GM12878_STD
            [ [id: sid, condition: cond], bam, file("${bam}.bai") ]
        }
        .set { ch_bam_bai }

    // Consensus peaks
    Channel
        .fromPath(params.consensus_peaks, checkIfExists: true)
        .map { bed -> [ [id: 'consensus'], bed ] }
        .set { ch_peaks }

    ATAC_ADVANCED_DOWNSTREAM(
        ch_bam_bai,
        Channel.empty(),
        ch_peaks,
        ch_genome_fasta, ch_txdb_pkg, ch_org_db, ch_homer_db
    )
}
