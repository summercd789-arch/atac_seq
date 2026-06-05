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
include { ACAT_QC_PROCESS       } from './subworkflows/local/acat_qc_process/main'
include { ACAT_HOST_REMOVAL     } from './subworkflows/local/acat_host_removal/main'
include { ACAT_MERGE_LIBRARIES  } from './subworkflows/local/acat_merge_libraries/main'
include { ACAT_COMPLEXITYQC     } from './subworkflows/local/acat_complexityqc/main'
include { ACAT_MERGE_SAMPLES    } from './subworkflows/local/acat_merge_samples/main'
include { ACAT_DIFFERENTIAL     } from './subworkflows/local/acat_differential/main'
include { ACAT_VISUALIZATION    } from './subworkflows/local/acat_visualization/main'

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
    ACAT_MERGE_LIBRARIES(
        ACAT_HOST_REMOVAL.out.markdup_bam,
        params.blacklist,
        params.mito_name
    )

    // Step 4: Complexity QC, Peak Calling, Annotation, Consensus, Differential
    ACAT_COMPLEXITYQC(
        ACAT_MERGE_LIBRARIES.out.filtered_bam,
        params.gene_bed,
        params.gtf,
        params.blacklist,
        params.input
    )

    // Step 5: Merge Across Replicates
    ACAT_MERGE_SAMPLES(
        ACAT_MERGE_LIBRARIES.out.filtered_bam,
        params.input
    )

    // Step 6: Differential Analysis on Merged Replicates
    ACAT_DIFFERENTIAL(
        ACAT_MERGE_SAMPLES.out.dedup_bam,
        params.gtf,
        params.blacklist,
        params.input
    )

    // Step 7: IGV Session + MultiQC Report
    ACAT_VISUALIZATION(
        ACAT_HOST_REMOVAL.out.markdup_bam,
        ACAT_COMPLEXITYQC.out.bigwig,
        ACAT_COMPLEXITYQC.out.peaks,
        params.fasta,
        ACAT_QC_PROCESS.out.fastqc_zip,
        ACAT_QC_PROCESS.out.trim_report,
        ACAT_HOST_REMOVAL.out.markdup_metrics,
        ACAT_COMPLEXITYQC.out.complexity_metrics,
        ACAT_COMPLEXITYQC.out.preseq_curve,
        ACAT_HOST_REMOVAL.out.flagstat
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
