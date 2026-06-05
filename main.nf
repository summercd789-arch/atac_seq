#!/usr/bin/env nextflow
/*
========================================================================================
    ACAT-seq: ATAC-seq Analysis Pipeline
    Modular pipeline with 7 subworkflows composing nf-core modules
========================================================================================
*/

nextflow.enable.dsl = 2

// Module paths use standard nf-core relative path conventions:
//   ../../../modules/nf-core/{tool}/main  (from subworkflows/local/{module}/main.nf)
//   ../{name}                              (sibling subworkflows in same directory)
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
if (!params.fasta) {
    log.error "ERROR: --fasta is required (reference genome)"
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

    // Step 3: Merge Libraries & Multi-step Filtering
    // Fix: join bam+bai into [meta, bam, bai] as Module 3 take expects
    ch_markdup_bam_bai = ACAT_HOST_REMOVAL.out.markdup_bam
        .join(ACAT_HOST_REMOVAL.out.bai, by: [0])
        .map { meta, bam, bai -> [meta, bam, bai] }
    ACAT_MERGE_LIBRARIES(
        ch_markdup_bam_bai,
        params.blacklist,
        params.mito_name
    )

    // Step 4: Complexity QC, Peak Calling, Annotation, Consensus, Differential
    // Fix: join bam+bai into [meta, bam, bai] as Module 4 take expects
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

    // Step 5: Merge Across Replicates — reuses ch_filtered_bam_bai (Dimension 7: fan-out)
    ACAT_MERGE_SAMPLES(
        ch_filtered_bam_bai,
        params.input
    )

    // Step 6: Differential Analysis on Merged Replicates
    // Fix: join bam+bai + add empty comparison_csv for optional take param
    ch_dedup_bam_bai = ACAT_MERGE_SAMPLES.out.dedup_bam
        .join(ACAT_MERGE_SAMPLES.out.dedup_bai, by: [0])
        .map { meta, bam, bai -> [meta, bam, bai] }
    ACAT_DIFFERENTIAL(
        ch_dedup_bam_bai,
        params.gtf,
        params.blacklist,
        params.input,
        Channel.empty()     // comparison_csv → optional, empty if not provided
    )

    // Step 7: IGV Session + MultiQC Report
    // Dimension 7: Fan-in from Modules 1-6 into Visualization
    ACAT_VISUALIZATION(
        ch_markdup_bam_bai,                           // ch_bam_files
        ACAT_COMPLEXITYQC.out.bigwig,                 // ch_bigwig_files
        ACAT_COMPLEXITYQC.out.peaks,                  // ch_peak_files
        params.fasta,                                 // ch_genome_fasta
        ACAT_QC_PROCESS.out.fastqc_raw_zip,           // ch_fastqc_reports — renamed after Module1 fix
        ACAT_QC_PROCESS.out.trim_log,                 // ch_trim_reports — emit renamed: trim_report→trim_log
        ACAT_HOST_REMOVAL.out.markdup_metrics,        // ch_alignment_metrics
        ACAT_COMPLEXITYQC.out.complexity_metrics,     // ch_complexity_metrics
        ACAT_COMPLEXITYQC.out.preseq_curve,           // ch_preseq_data
        ACAT_HOST_REMOVAL.out.flagstat                // ch_flagstat_reports
    )
}

/*
========================================================================================
    EXECUTION
========================================================================================
*/
workflow {
    ACATSEQ()
}
