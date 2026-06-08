#!/usr/bin/env nextflow
/*
========================================================================================
    ACAT-seq: ATAC-seq Analysis Pipeline
    Modular pipeline with 7 subworkflows composing nf-core modules
========================================================================================
*/

nextflow.enable.dsl = 2

/*
========================================================================================
    IMPORT SUBWORKFLOWS
========================================================================================
*/
include { ACAT_QC_PROCESS       } from './tool/acat_qc_process/main'
include { ACAT_HOST_REMOVAL     } from './tool/acat_host_removal/main'
include { ACAT_MERGE_LIBRARIES  } from './tool/acat_merge_libraries/main'
include { ACAT_COMPLEXITYQC     } from './tool/acat_complexityqc/main'
include { ACAT_MERGE_SAMPLES    } from './tool/acat_merge_samples/main'
include { ACAT_DIFFERENTIAL     } from './tool/acat_differential/main'
include { ACAT_VISUALIZATION    } from './tool/acat_visualization/main'

/*
========================================================================================
    PARAMETER VALIDATION
========================================================================================
*/
if (!params.input) {
    log.error "ERROR: --input is required (samplesheet.csv)"
    System.exit(1)
}
// Fix: genome-aware validation — suggest --genome if fasta is not set
if (!params.fasta) {
    log.error "ERROR: --fasta or --genome is required (reference genome FASTA)"
    System.exit(1)
}
if (!(params.aligner in ['bwa', 'bowtie2', 'chromap', 'star'])) {
    log.error "ERROR: --aligner must be one of: bwa, bowtie2, chromap, star"
    System.exit(1)
}

/*
========================================================================================
    WORKFLOW ENTRY
========================================================================================
*/
workflow ACATSEQ {

    // Collect versions from all modules (Dimension 7: fan-in)
    ch_versions = Channel.empty()

    //
    // Step 1: QC & Adapter Trimming
    //
    ACAT_QC_PROCESS(
        Channel.fromFilePairs(params.input)
    )
    ch_versions = ch_versions.mix(ACAT_QC_PROCESS.out.versions)

    //
    // Step 2: Alignment & Mark Duplicates
    //
    ACAT_HOST_REMOVAL(
        ACAT_QC_PROCESS.out.trimmed_reads,
        params.fasta,
        params.aligner
    )
    ch_versions = ch_versions.mix(ACAT_HOST_REMOVAL.out.versions)

    //
    // Step 3: Merge Libraries & Multi-step Filtering
    // Fix: join bam+bai into [meta, bam, bai]
    //
    ch_markdup_bam_bai = ACAT_HOST_REMOVAL.out.markdup_bam
        .join(ACAT_HOST_REMOVAL.out.bai, by: [0])
        .map { meta, bam, bai -> [meta, bam, bai] }

    // 🔴 Fix: fan-out — same channel consumed by Module 3 AND Module 7
    ch_markdup_bam_bai
        .into { ch_bam_for_merge_lib; ch_bam_for_viz }

    ACAT_MERGE_LIBRARIES(
        ch_bam_for_merge_lib,
        params.blacklist,
        params.mito_name
    )
    ch_versions = ch_versions.mix(ACAT_MERGE_LIBRARIES.out.versions)

    //
    // Step 4/5: Fan-out — same filtered bam to COMPLEXITYQC + MERGE_SAMPLES
    //
    ch_filtered_bam_bai = ACAT_MERGE_LIBRARIES.out.filtered_bam
        .join(ACAT_MERGE_LIBRARIES.out.filtered_bai, by: [0])
        .map { meta, bam, bai -> [meta, bam, bai] }

    // 🔴 Fix: fan-out — split channel for two downstream consumers
    ch_filtered_bam_bai
        .into { ch_bam_for_qc; ch_bam_for_merge_samples }

    ACAT_COMPLEXITYQC(
        ch_bam_for_qc,
        params.gene_bed,
        params.gtf,
        params.blacklist,
        params.input
    )
    ch_versions = ch_versions.mix(ACAT_COMPLEXITYQC.out.versions)

    ACAT_MERGE_SAMPLES(
        ch_bam_for_merge_samples,
        params.input
    )
    ch_versions = ch_versions.mix(ACAT_MERGE_SAMPLES.out.versions)

    //
    // Step 6: Differential Analysis on Merged Replicates
    //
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
    ch_versions = ch_versions.mix(ACAT_DIFFERENTIAL.out.versions)

    //
    // Step 7: IGV Session + MultiQC Report
    // 🔴 Fix: use fan-out copy (ch_bam_for_viz), not the original (already consumed)
    //
    ACAT_VISUALIZATION(
        ch_bam_for_viz,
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
    ch_versions = ch_versions.mix(ACAT_VISUALIZATION.out.versions)
}

/*
========================================================================================
    EXECUTION
========================================================================================
*/
workflow {
    ACATSEQ()
}
