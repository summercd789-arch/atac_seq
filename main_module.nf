#!/usr/bin/env nextflow
/*
========================================================================================
    ACAT-seq: ATAC-seq Analysis Pipeline (DSL2 Linear)
    M1 → M2 → M3 → M4 → M5 → M6 → M7
========================================================================================
*/

nextflow.enable.dsl = 2

include { INPUT_CHECK          } from './subworkflows/local/input_check'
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

    // [0] INPUT_CHECK — parse samplesheet CSV → [meta, [fastq1, fastq2]] channels
    INPUT_CHECK(
        Channel.fromPath(params.input),
        params.seq_center,
        params.with_control
    )

    // [1] QC_PROCESS — FASTQC raw + TrimGalore + FASTQC trimmed
    ACAT_QC_PROCESS( INPUT_CHECK.out.reads )

    // [2] HOST_REMOVAL — Align + MarkDuplicates
    ACAT_HOST_REMOVAL(
        ACAT_QC_PROCESS.out.trimmed_reads,
        params.fasta,
        params.aligner
    )

    // [3] MERGE_LIBRARIES — Merge + Re-markDup + 7a-7k filtering
    ACAT_MERGE_LIBRARIES(
        ACAT_HOST_REMOVAL.out.markdup_bam
            .join(ACAT_HOST_REMOVAL.out.bai, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.blacklist,
        params.mito_name
    )

    // [4] COMPLEXITY_QC — Complexity + bigWig + MACS2 + HOMER + Consensus + ATAQV
    ACAT_COMPLEXITYQC(
        ACAT_MERGE_LIBRARIES.out.filtered_bam
            .join(ACAT_MERGE_LIBRARIES.out.filtered_bai, by: [0])
            .join(ACAT_MERGE_LIBRARIES.out.flagstat, by: [0])
            .map { meta, bam, bai, flagstat -> [meta, bam, bai, flagstat] },
        params.gene_bed,
        params.gtf,
        params.blacklist,
        params.input
    )

    // [5] MERGE_SAMPLES — waits for COMPLEXITYQC (dep: M4→M5 via combine)
    ACAT_MERGE_SAMPLES(
        ACAT_MERGE_LIBRARIES.out.merged_bam
            // Use collected peaks only as a completion barrier for M4 -> M5.
            // Do not merge peak tuple fields into the BAM tuple consumed here.
            .combine(ACAT_COMPLEXITYQC.out.peaks.collect().map { true })
            .map { meta, bam, _peaks_done -> [meta, bam, []] },
        params.input
    )

    // [6] DIFFERENTIAL — MACS2 peaks + Consensus + featureCounts + DESeq2
    ACAT_DIFFERENTIAL(
        ACAT_MERGE_SAMPLES.out.dedup_bam
            .join(ACAT_MERGE_SAMPLES.out.dedup_bai, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.gtf,
        params.blacklist,
        params.input,
        Channel.empty()
    )

    // [7] VISUALIZATION — IGV session + MultiQC report
    ACAT_VISUALIZATION(
        Channel.empty(),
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
