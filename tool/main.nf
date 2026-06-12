#!/usr/bin/env nextflow
/*
========================================================================================
    ATAC-seq: ATAC-seq Analysis Pipeline (DSL2 Linear)
    M1 → M2 → M3 → M4 → M5 → M6 → M7
========================================================================================
*/

nextflow.enable.dsl = 2

include { INPUT_CHECK          } from './subworkflows/local/input_check'
include { ATAC_QC_PROCESS       } from './tool/atac_qc_process/main'
include { ATAC_HOST_REMOVAL     } from './tool/atac_host_removal/main'
include { ATAC_MERGE_LIBRARIES  } from './tool/atac_merge_libraries/main'
include { ATAC_COMPLEXITY_QC    } from './tool/atac_complexityqc/main'
include { ATAC_MERGE_SAMPLES    } from './tool/atac_merge_samples/main'
include { ATAC_DIFFERENTIAL     } from './tool/atac_differential/main'
include { ATAC_VISUALIZATION    } from './tool/atac_visualization/main'

if (!params.input)  { log.error "ERROR: --input is required"; System.exit(1) }
if (!params.fasta)  { log.error "ERROR: --fasta or --genome is required. Use --genome hg19 (or GRCh38, mm10)"; System.exit(1) }
if (!(params.aligner in ['bwa', 'bowtie2', 'chromap', 'star'])) { log.error "ERROR: --aligner must be: bwa, bowtie2, chromap, star"; System.exit(1) }

workflow ATACSEQ {

    // [0] INPUT_CHECK — parse samplesheet CSV → [meta, [fastq1, fastq2]] channels
    INPUT_CHECK(
        Channel.fromPath(params.input, checkIfExists: true),
        params.seq_center,
        params.with_control
    )

    // [1] QC_PROCESS — FASTQC raw + TrimGalore + FASTQC trimmed
    ATAC_QC_PROCESS( INPUT_CHECK.out.reads )

    // [2] HOST_REMOVAL — Align + MarkDuplicates
    ATAC_HOST_REMOVAL(
        ATAC_QC_PROCESS.out.trimmed_reads,
        params.fasta,
        params.aligner
    )

    // [3] MERGE_LIBRARIES — Merge + Re-markDup + 7a-7k filtering
    ATAC_MERGE_LIBRARIES(
        ATAC_HOST_REMOVAL.out.markdup_bam
            .join(ATAC_HOST_REMOVAL.out.bai, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.blacklist,
        params.mito_name,
        Channel.value(file(params.bamtools_filter_se_config, checkIfExists: true)),
        Channel.value(file(params.bamtools_filter_pe_config, checkIfExists: true)),
        Channel.fromPath("${projectDir}/bin/bampe_rm_orphan.py", checkIfExists: true)
    )

    // [4] COMPLEXITY_QC — Complexity + bigWig + MACS2 + HOMER + Consensus + ATAQV
    ATAC_COMPLEXITY_QC(
        ATAC_MERGE_LIBRARIES.out.filtered_bam
            .join(ATAC_MERGE_LIBRARIES.out.filtered_bai, by: [0])
            .join(ATAC_MERGE_LIBRARIES.out.flagstat, by: [0])
            .map { meta, bam, bai, flagstat -> [meta, bam, bai, flagstat] },
        params.gene_bed,
        params.gtf,
        params.blacklist,
        params.input,
        Channel.fromPath("${projectDir}/assets/multiqc/merged_library_peak_count_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_library_frip_score_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_library_peak_annotation_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_library_deseq2_pca_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_library_deseq2_clustering_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/autosomes.txt", checkIfExists: true)
    )

    // [5] MERGE_SAMPLES — waits for COMPLEXITYQC (dep: M4→M5 via combine)
    ATAC_MERGE_SAMPLES(
        ATAC_MERGE_LIBRARIES.out.merged_bam
            // Use collected peaks only as a completion barrier for M4 -> M5.
            // Do not merge peak tuple fields into the BAM tuple consumed here.
            .combine(ATAC_COMPLEXITY_QC.out.peaks.collect().map { true })
            .map { meta, bam, _peaks_done -> [meta, bam, []] },
        params.input
    )

    // [6] DIFFERENTIAL — MACS2 peaks + Consensus + featureCounts + DESeq2
    ATAC_DIFFERENTIAL(
        ATAC_MERGE_SAMPLES.out.dedup_bam
            .join(ATAC_MERGE_SAMPLES.out.dedup_bai, by: [0])
            .map { meta, bam, bai -> [meta, bam, bai] },
        params.gtf,
        params.blacklist,
        params.input,
        Channel.empty(),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_replicate_peak_count_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_replicate_frip_score_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_replicate_peak_annotation_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_replicate_deseq2_pca_header.txt", checkIfExists: true),
        Channel.fromPath("${projectDir}/assets/multiqc/merged_replicate_deseq2_clustering_header.txt", checkIfExists: true)
    )

    // [7] VISUALIZATION — IGV session + MultiQC report
    ATAC_VISUALIZATION(
        Channel.empty(),
        ATAC_COMPLEXITY_QC.out.bigwig,
        ATAC_COMPLEXITY_QC.out.peaks,
        params.fasta,
        ATAC_QC_PROCESS.out.fastqc_raw_zip,
        ATAC_QC_PROCESS.out.trim_log,
        ATAC_HOST_REMOVAL.out.markdup_metrics,
        ATAC_COMPLEXITY_QC.out.complexity_metrics,
        ATAC_COMPLEXITY_QC.out.preseq_curve,
        ATAC_HOST_REMOVAL.out.flagstat,
        Channel.fromPath("${projectDir}/assets/multiqc_config.yml", checkIfExists: true)
    )
}

workflow {
    ATACSEQ()
}
