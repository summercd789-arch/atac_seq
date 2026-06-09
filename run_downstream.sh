  nextflow run ./workflows/main.nf \
    -profile singularity \
    -offline \
    -c up_custom.config \
    --genome sacCer3 \
    --bam_dir result/bwa/merged_library \
    --consensus_peaks result/bwa/merged_library/macs2/broad_peak/consensus/consensus_peaks.mLb.clN.bed
 
