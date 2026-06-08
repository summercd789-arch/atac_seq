#!/usr/bin/env nextflow
/*
========================================================================================
    ACAT-seq: ATAC-seq Analysis Pipeline
    Mixed linear + parallel — .into{} before .join() to avoid DataflowBroadcast
========================================================================================
*/

nextflow.enable.dsl = 2

include { ACAT_QC_PROCESS       } from './tool/acat_qc_process/main'
include { ACAT_HOST_REMOVAL     } from './tool/acat_host_removal/main'
include { ACAT_MERGE_LIBRARIES  } from './tool/acat_merge_libraries/main'
include { ACAT_COMPLEXITYQC     } from './tool/acat_complexityqc/main'
include { ACAT_MERGE_SAMPLES    } from './tool/acat_merge_samples/main'
include { ACAT_DIFFERENTIAL     } from './tool/acat_differential/main'
include { ACAT_VISUALIZATION    } from './tool/acat_visualization/main'

if (!params.input)  { log.error "ERROR: --input is required"; System.exit(1) }
if (!params.fasta)  { log.error "ERROR: --fasta or --genome is required. Use --genome hg19 (or GRCh38, mm10)"; System.exit(1) }
if (!(params.aligner in ['bwa', 'bowtie2', 'chromap', 'star'])) { log.error "ERROR: --aligner must be: bwa, bowtie2, chromap, star"; System.exit(1) }

workflow ACATSEQ {

    // [1] QC_PROCESS
    ACAT_QC_PROCESS( Channel.fromFilePairs(params.input) )

    // [2] HOST_REMOVAL
    ACAT_HOST_REMOVAL(
        ACAT_QC_PROCESS.out.trimmed_reads,
        params.fasta,
        params.aligner
    )

    //
    // Fan-out A: markdup_bam + bai → Module 3 (MERGE) + Module 7 (VISUALIZATION)
    // .into{} called BEFORE .join() — on raw queue channels, not DataflowBroadcast
    //
    ACAT_HOST_REMOVAL.out.markdup_bam
        .into { ch_bam_for_lib; ch_bam_for_viz }
    ACAT_HOST_REMOVAL.out.bai
        .into { ch_bai_for_lib; ch_bai_for_viz }

    // [3] MERGE_LIBRARIES
    ACAT_MERGE_LIBRARIES(
        ch_bam_for_lib
            .join(ch_bai_for_lib, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.blacklist,
        params.mito_name
    )

    //
    // Fan-out B: filtered_bam + filtered_bai → Module 4 (QC) + Module 5 (MERGE_SAMPLES)
    //
    ACAT_MERGE_LIBRARIES.out.filtered_bam
        .into { ch_filtered_for_qc; ch_filtered_for_merge }
    ACAT_MERGE_LIBRARIES.out.filtered_bai
        .into { ch_bai_for_qc; ch_bai_for_merge }

    // [4] COMPLEXITY_QC
    ACAT_COMPLEXITYQC(
        ch_filtered_for_qc
            .join(ch_bai_for_qc, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.gene_bed,
        params.gtf,
        params.blacklist,
        params.input
    )

    // [5] MERGE_SAMPLES
    ACAT_MERGE_SAMPLES(
        ch_filtered_for_merge
            .join(ch_bai_for_merge, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.input
    )

    // [6] DIFFERENTIAL
    ACAT_DIFFERENTIAL(
        ACAT_MERGE_SAMPLES.out.dedup_bam
            .join(ACAT_MERGE_SAMPLES.out.dedup_bai, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.gtf,
        params.blacklist,
        params.input,
        Channel.empty()
    )

    // [7] VISUALIZATION — uses ch_bam_for_viz + ch_bai_for_viz from Fan-out A
    ACAT_VISUALIZATION(
        ch_bam_for_viz
            .join(ch_bai_for_viz, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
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

workflow {
    ACATSEQ()
}
