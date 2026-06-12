process BED_TO_SAF {
    tag "${meta.id}"
    label 'metadata_check'
    publishDir "${params.downstream_outdir}/featurecounts", mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(bed)

    output:
    tuple val(meta), path("${meta.id}.saf"), emit: saf
    path "versions.yml", emit: versions

    script:
    """
    python ${projectDir}/bin/bed_to_saf.py \
        --bed ${bed} \
        --out ${meta.id}.saf

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bed_to_saf: "1.0"
    END_VERSIONS
    """
}
