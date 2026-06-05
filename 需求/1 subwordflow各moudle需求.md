# 任务：严格按CSV文件module列精确整合ATACseq Process

## 角色定义
你是一名资深 Nextflow Workflow Architect 和 Bioinformatics Pipeline Engineer，
精通ATAC-seq数据分析流程设计与模块化重构。

## 核心约束
1. **禁止自行推断模块内容**
2. **必须严格按CSV文件中的`module`列值进行分组**
3. **Stage & Branch必须与CSV完全一致，不得修改或合并**

## 输入文件
CSV文件：down_atac_parameters_fix.xlsx

## Step 1：严格按CSV的module列分组

### 模块定义表（严格从CSV提取，禁止修改）

| 模块ID | 模块名称（CSV module列） | CSV中Stage & Branch（精确值） |
|--------|--------------------------|------------------------------|
| 1 | ACAT_QC_PROCESS | 1. Raw Read QC<br>2. Adapter Trimming |
| 2 | ACAT_HOST_REMOVAL | 3. Alignment (Choice of aligner)<br>4. Mark Duplicates |
| 3 | ACAT_Merge_Libraries | 5. Merge Libraries (same sample)<br>6. Re-mark Duplicates<br>7a. Filter: remove mitochondrial reads<br>7b. Filter: blacklisted regions<br>7c. Filter: remove duplicates<br>7d. Filter: keep primary alignments<br>7e. Filter: remove unmapped<br>7f. Filter: remove multi-mapping<br>7g. Filter: mismatches >4<br>7h. Filter: soft-clipped reads<br>7i. Filter: insert size >2kb<br>7j. Filter: discordant pairs (Pysam)<br>7k. Filter: both pair pass (Pysam) |
| 4 | ACAT_COMPLEXITYQC | 8. Complexity QC<br>9. Create normalized bigWig (scaled to 1M)<br>10. Gene-body meta-profile<br>11. Genome-wide enrichment (vs control)<br>12. Peak Calling<br>13. Annotate peaks<br>14. Consensus peakset <br>15. Count reads in consensus peaks<br>16. Differential accessibility<br>17. ATAC-seq QC report|
| 5 | ACAT_Merge_Samples | 18. Merge filtered alignments across replicates<br>19. Re-mark duplicates (after merge)<br>20. Remove duplicate reads (SAMtools)<br>21. Create normalized bigWig (merged replicates) |
| 6 | ACAT_DIFFERENTIAL | 22. Call peaks (merged replicates)<br>23. Annotate peaks (merged)<br>24. Consensus peakset (merged)<br>25. Count reads
(merged)<br>26. Differential accessibility (merged)|
| 7 | ACAT_VISUALIZATION | 27. Create IGV session<br>28. Present QC results |

## Step 2：为每个模块提取参数

从CSV中提取每个module对应的所有参数行，字段包括：
- Name（参数名）
- Label（英文标签）
- Description（中文说明）
- Type（Integer/Boolean/String/Float）
- Default（默认值）
- CLI Example（命令行示例）
- Advanced（0=普通，1=高级）
- Tool & Subcommand（所属工具）

## Step 3：验证规则
- [ ] 所有CSV行都已按module列分配到对应模块
- [ ] 无Stage被遗漏或重复分配
- [ ] module列为空或不明确的行需单独列出待确认