process SUBREAD_FEATURECOUNTS {
    tag "${meta.id}"
    label 'featurecounts'
    publishDir "${params.downstream_outdir}/featurecounts", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(bams), val(sample_ids), val(paired_flags)
    path annotation
    val annotation_format

    output:
    tuple val(meta), path("${meta.id}.featureCounts.txt"), emit: counts
    tuple val(meta), path("${meta.id}.featureCounts.txt.summary"), emit: summary
    tuple val(meta), path("${meta.id}.featureCounts.matrix.tsv"), emit: matrix
    path "versions.yml", emit: versions

    script:
    def paired = paired_flags.every { it.toString().toLowerCase() in ['true', '1', 'yes', 'y'] } ? '-p' : ''
    def strand = params.featurecounts_strand ?: 0
    def min_overlap = params.featurecounts_min_overlap ?: 1
    """
    featureCounts \
        -F ${annotation_format} \
        ${paired} \
        -s ${strand} \
        --minOverlap ${min_overlap} \
        -T ${task.cpus} \
        -a ${annotation} \
        -o ${meta.id}.featureCounts.txt \
        ${bams.join(' ')}

    awk 'BEGIN{OFS="\\t"} /^#/ {next} NR==1 {printf "FeatureID"; for(i=7;i<=NF;i++){printf OFS \$i}; print ""; next} {printf \$1; for(i=7;i<=NF;i++){printf OFS \$i}; print ""}' \
        ${meta.id}.featureCounts.txt > ${meta.id}.featureCounts.matrix.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        subread: \$(featureCounts -v 2>&1 | sed 's/featureCounts v//')
    END_VERSIONS
    """
}
