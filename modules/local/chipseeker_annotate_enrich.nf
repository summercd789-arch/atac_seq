process CHIPSEEKER_ANNOTATE_ENRICH {
    tag "${meta.id}"
    label 'chipseeker'
    publishDir { "${params.downstream_outdir}/chipseeker/${meta.id}" }, mode: params.publish_dir_mode ?: 'copy', overwrite: true

    input:
    tuple val(meta), path(peaks_bed)
    val txdb_pkg
    val org_db

    output:
    tuple val(meta), path("${meta.id}.peak_annotation.csv"), emit: annotation_csv
    tuple val(meta), path("${meta.id}.go_enrichment.csv"), emit: go_csv
    tuple val(meta), path("${meta.id}.kegg_enrichment.csv"), emit: kegg_csv
    tuple val(meta), path("${meta.id}.peak_pie_chart.pdf"), emit: pie_chart
    tuple val(meta), path("${meta.id}.go_dotplot.pdf"), emit: go_dotplot
    tuple val(meta), path("${meta.id}.chip_go.mqc.tsv"), emit: mqc_go_tsv
    tuple val(meta), path("${meta.id}.chip_kegg.mqc.tsv"), emit: mqc_kegg_tsv
    path "versions.yml", emit: versions

    script:
    """
    Rscript - <<'REOF'
    suppressPackageStartupMessages({
        library(ChIPseeker)
        library(clusterProfiler)
        library(${txdb_pkg}, character.only = TRUE)
        library(${org_db}, character.only = TRUE)
        library(ggplot2)
    })

    txdb <- get("${txdb_pkg}", asNamespace("${txdb_pkg}"))
    orgdb <- get("${org_db}", asNamespace("${org_db}"))

    peaks <- readPeakFile("${peaks_bed}")
    peak_anno <- annotatePeak(
        peaks,
        tssRegion = c(-${params.chipseeker_tss_upstream}, ${params.chipseeker_tss_downstream}),
        TxDb = txdb,
        annoDb = "${org_db}"
    )

    write.csv(as.data.frame(peak_anno), file = "${meta.id}.peak_annotation.csv", row.names = FALSE)

    pdf("${meta.id}.peak_pie_chart.pdf", width = 8, height = 6)
    plotAnnoPie(peak_anno)
    dev.off()

    entrez_ids <- unique(as.data.frame(peak_anno)\$geneId)
    entrez_ids <- entrez_ids[!is.na(entrez_ids)]

    if (length(entrez_ids) > 0) {
        ego <- enrichGO(
            gene = entrez_ids,
            OrgDb = orgdb,
            ont = "${params.chipseeker_enrich_ontology}",
            pvalueCutoff = ${params.chipseeker_pvalue_cutoff},
            qvalueCutoff = ${params.chipseeker_qvalue_cutoff},
            pAdjustMethod = "BH",
            readable = TRUE
        )
        write.csv(as.data.frame(ego), file = "${meta.id}.go_enrichment.csv", row.names = FALSE)

        if (nrow(as.data.frame(ego)) > 0) {
            pdf("${meta.id}.go_dotplot.pdf", width = 10, height = 8)
            print(dotplot(ego, showCategory = 20))
            dev.off()

            go_df <- as.data.frame(ego)
            go_top <- head(go_df[order(go_df\$pvalue), ], 20)
            sink("${meta.id}.chip_go.mqc.tsv")
            cat("# plot_type: 'bargraph'\\n")
            cat("# section_name: 'GO Biological Process (Top 20)'\\n")
            cat("# description: 'GO enrichment sorted by p-value'\\n")
            cat("Term\\tCount\\tp.adjust\\n")
            sink()
            write.table(go_top[, c("Description", "Count", "p.adjust")],
                file = "${meta.id}.chip_go.mqc.tsv", sep = "\\t",
                row.names = FALSE, col.names = FALSE, append = TRUE, quote = FALSE)
        } else {
            write.table(data.frame(Term = "No enriched GO terms", Count = 0, p.adjust = NA),
                file = "${meta.id}.chip_go.mqc.tsv", sep = "\\t", row.names = FALSE, quote = FALSE)
        }
    } else {
        write.csv(data.frame(Note = "No genes annotated for enrichment"),
            file = "${meta.id}.go_enrichment.csv", row.names = FALSE)
        write.table(data.frame(Term = "No genes annotated", Count = 0, p.adjust = NA),
            file = "${meta.id}.chip_go.mqc.tsv", sep = "\\t", row.names = FALSE, quote = FALSE)
    }

    if (length(entrez_ids) > 0) {
        ekegg <- enrichKEGG(
            gene = entrez_ids,
            organism = "hsa",
            pvalueCutoff = ${params.chipseeker_pvalue_cutoff},
            pAdjustMethod = "BH"
        )
        write.csv(as.data.frame(ekegg), file = "${meta.id}.kegg_enrichment.csv", row.names = FALSE)

        if (nrow(as.data.frame(ekegg)) > 0) {
            kegg_df <- as.data.frame(ekegg)
            kegg_top <- head(kegg_df[order(kegg_df\$pvalue), ], 20)
            sink("${meta.id}.chip_kegg.mqc.tsv")
            cat("# plot_type: 'bargraph'\\n")
            cat("# section_name: 'KEGG Pathway Enrichment (Top 20)'\\n")
            cat("# description: 'KEGG enrichment sorted by p-value'\\n")
            cat("Pathway\\tCount\\tp.adjust\\n")
            sink()
            write.table(kegg_top[, c("Description", "Count", "p.adjust")],
                file = "${meta.id}.chip_kegg.mqc.tsv", sep = "\\t",
                row.names = FALSE, col.names = FALSE, append = TRUE, quote = FALSE)
        } else {
            write.table(data.frame(Pathway = "No enriched KEGG pathways", Count = 0, p.adjust = NA),
                file = "${meta.id}.chip_kegg.mqc.tsv", sep = "\\t", row.names = FALSE, quote = FALSE)
        }
    } else {
        write.csv(data.frame(Note = "No genes annotated for KEGG enrichment"),
            file = "${meta.id}.kegg_enrichment.csv", row.names = FALSE)
        write.table(data.frame(Pathway = "No genes annotated", Count = 0, p.adjust = NA),
            file = "${meta.id}.chip_kegg.mqc.tsv", sep = "\\t", row.names = FALSE, quote = FALSE)
    }
    REOF

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        chipseeker: \$(Rscript -e 'cat(as.character(packageVersion("ChIPseeker")))' 2>/dev/null || echo 'unknown')
        clusterprofiler: \$(Rscript -e 'cat(as.character(packageVersion("clusterProfiler")))' 2>/dev/null || echo 'unknown')
    END_VERSIONS
    """
}
