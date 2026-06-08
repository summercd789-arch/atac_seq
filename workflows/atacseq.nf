//
// ATAC-seq Main Workflow — orchestrates 7 ACAT subworkflows
// This is the primary entry point called from main.nf
//
// Matches workflow-definition.json compile_options.main_workflow
//

include { ACAT_QC_PROCESS       } from '../tool/acat_qc_process/main'
include { ACAT_HOST_REMOVAL     } from '../tool/acat_host_removal/main'
include { ACAT_MERGE_LIBRARIES  } from '../tool/acat_merge_libraries/main'
include { ACAT_COMPLEXITYQC     } from '../tool/acat_complexityqc/main'
include { ACAT_MERGE_SAMPLES    } from '../tool/acat_merge_samples/main'
include { ACAT_DIFFERENTIAL     } from '../tool/acat_differential/main'
include { ACAT_VISUALIZATION    } from '../tool/acat_visualization/main'

workflow ATACSEQ {

    // Step 1: QC & Adapter Trimming
    ACAT_QC_PROCESS(
        Channel.fromFilePairs(params.input)
    )

    // Step 2: Alignment & Mark Duplicates
    ACAT_HOST_REMOVAL(
        ACAT_QC_PROCESS.out.trimmed_reads,
        params.fasta,
        params.aligner
    )

    // Step 3: Merge Libraries — join bam+bai
    ch_markdup_bam_bai = ACAT_HOST_REMOVAL.out.markdup_bam
        .join(ACAT_HOST_REMOVAL.out.bai, by: [0])
        .map { meta, bam, bai -> [meta, bam, bai] }
    ACAT_MERGE_LIBRARIES(
        ch_markdup_bam_bai,
        params.blacklist,
        params.mito_name
    )

    // Step 4/5: Fan-out — same filtered bam to both modules
    ch_filtered_bam_bai = ACAT_MERGE_LIBRARIES.out.filtered_bam
        .join(ACAT_MERGE_LIBRARIES.out.filtered_bai, by: [0])
        .map { meta, bam, bai -> [meta, bam, bai] }

    ACAT_COMPLEXITYQC(
        ch_filtered_bam_bai,
        params.gene_bed,
        params.gtf,
        params.blacklist,
        params.input
    )

    ACAT_MERGE_SAMPLES(
        ch_filtered_bam_bai,
        params.input
    )

    // Step 6: Differential Analysis
    ch_dedup_bam_bai = ACAT_MERGE_SAMPLES.out.dedup_bam
        .join(ACAT_MERGE_SAMPLES.out.dedup_bai, by: [0])
        .map { meta, bam, bai -> [meta, bam, bai] }
    ACAT_DIFFERENTIAL(
        ch_dedup_bam_bai,
        params.gtf,
        params.blacklist,
        params.input,
        Channel.empty()
    )

    // Step 7: IGV + MultiQC — Fan-in from all upstream modules
    ACAT_VISUALIZATION(
        ch_markdup_bam_bai,
        ACAT_COMPLEXITYQC.out.bigwig,
        ACAT_COMPLEXITYQC.out.peaks,
        params.fasta,
        ACAT_QC_PROCESS.out.fastqc_raw_zip,
        ACAT_QC_PROCESS.out.trim_log,
        ACAT_HOST_REMOVAL.out.markdup_metrics,
        ACAT_COMPLEXITYQC.out.complexity_metrics,
        ACAT_COMPLEXITYQC.out.preseq_curve,
        ACAT_HOST_REMOVAL.out.flagstat
    )
}
