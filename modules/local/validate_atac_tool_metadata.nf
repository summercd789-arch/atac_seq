process VALIDATE_ATAC_TOOL_METADATA {
    tag "${tool}"
    label 'metadata_check'

    input:
    val tool
    path metadata
    val required_cols
    val file_cols
    val optional_file_cols
    val non_empty_cols
    val suffix_map
    val genome
    val genome_keys
    val annotation
    val annotation_suffixes
    val launch_dir

    output:
    tuple val(tool), path("validated_metadata.csv"), path("${tool}.metadata_validation.txt"), emit: validated

    script:
    """
    python ${projectDir}/bin/validate_atac_tool_metadata.py \
        --tool '${tool}' \
        --metadata '${metadata}' \
        --required-cols '${required_cols}' \
        --file-cols '${file_cols}' \
        --optional-file-cols '${optional_file_cols}' \
        --non-empty-cols '${non_empty_cols}' \
        --suffix-map '${suffix_map}' \
        --genome '${genome}' \
        --genome-keys '${genome_keys}' \
        --annotation '${annotation}' \
        --annotation-suffixes '${annotation_suffixes}' \
        --launch-dir '${launch_dir}' \
        > ${tool}.metadata_validation.txt

    cp ${metadata} validated_metadata.csv
    """
}
