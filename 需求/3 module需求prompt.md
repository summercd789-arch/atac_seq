# AI提示词：生成 module1 ACAT_QC_PROCESS Subworkflow

## 角色定义
你是一名资深Nextflow Pipeline Engineer，精通nf-core规范和ATAC-seq数据分析流程设计。

## 任务描述
根据以下规范，生成完整的 `ACAT_QC_PROCESS` subworkflow代码，包括main.nf和meta.yml文件。

---

## 模块基本信息

| 属性 | 值 |
|------|-----|
| 模块ID | 1 |
| 模块名称 | ACAT_QC_PROCESS |
| 功能描述 | Raw Read QC：通过FastQC评估原始数据质量；使用Trim Galore去除引物序列和低质量片段 |

## CSV来源Stage
- 1. Raw Read QC
- 2. Adapter Trimming

---

## TAKE - 输入通道要求

### ch_reads
- **格式**: `[ val(meta), [ path(read1), path(read2) ] ]`
- **描述**: 原始测序reads文件通道
- **meta必须包含字段**: 
  - id (String, 必需): 样本唯一标识符
  - single_end (Boolean, 必需): 是否单端测序
  - lane (String, 可选): 测序lane编号
- **支持文件格式**: .fastq, .fq, .fastq.gz, .fq.gz
- **必需**: 是

---

## MAIN - 处理步骤要求

### Step 1: Raw Read QC (FastQC)

**工具**: FastQC

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| threads | Threads | Integer | 4 | `-t 4` | 运行线程数；用于加速质量评估 |
| quiet | Quiet Mode | Boolean | False | `--quiet` | 静默模式；减少标准输出日志 |

**输出文件**: `*_fastqc.html`, `*_fastqc.zip`

### Step 2: Adapter Trimming (Trim Galore!)

**工具**: Trim Galore!

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| quality | Quality Cutoff | Integer | 20 | `-q 20` | 切除3端低质量碱基的Phred得分阈值 |
| length | Min Length | Integer | 20 | `--length 20` | 过滤并丢弃修剪后长度小于此值的reads |
| paired | Paired-End | Boolean | True | `--paired` | 指定输入为双端测序数据 |

**输出文件**: `*_val_1.fq.gz`, `*_val_2.fq.gz`, `*_trimming_report.txt`

---

## EMIT - 输出通道要求

| emit名称 | 格式 | 来源 | 描述 |
|----------|------|------|------|
| trimmed_reads | `[val(meta), [path(*_val_1.fq.gz), path(*_val_2.fq.gz)]]` | TRIM_GALORE.out.reads | 修剪后的reads文件 |
| fastqc_html | `[val(meta), path(*_fastqc.html)]` | FASTQC.out.html | FastQC HTML报告 |
| fastqc_zip | `[val(meta), path(*_fastqc.zip)]` | FASTQC.out.zip | FastQC ZIP压缩包 |
| trim_report | `[val(meta), path(*_trimming_report.txt)]` | TRIM_GALORE.out.report | 修剪报告 |
| versions | `[path(versions.yml)]` | ch_versions | 软件版本信息 |

---

## 错误防护要求

### 输入验证
1. 验证reads文件是否存在且size > 0
2. 检查文件扩展名是否为支持的FASTQ格式
3. 双端数据必须同时存在R1和R2文件
4. 验证meta.id和meta.single_end字段存在

### 运行时检查
5. 检查FastQC输出HTML和ZIP文件是否成功生成
6. 若修剪后reads数为0，输出ERROR并终止
7. 若修剪后reads数量下降超过50%，输出WARNING

### 错误回退机制
- 使用errorStrategy 'retry'，maxRetries 2
- 捕获常见退出码 [143,137,104,134,139] 进行重试
- 失败时记录详细错误日志

---

## 输出目录结构要求
results/01_qc_process/
├── fastqc/
│   ├── {sample_id}_R1_fastqc.html
│   ├── {sample_id}_R1_fastqc.zip
│   ├── {sample_id}_R2_fastqc.html
│   └── {sample_id}_R2_fastqc.zip
└── trim_galore/
├── {sample_id}_R1_val_1.fq.gz
├── {sample_id}_R2_val_2.fq.gz
└── {sample_id}_trimming_report.txt

---

## 依赖关系

- **上游**: 无（流程起点）
- **下游**: ACAT_HOST_REMOVAL
# Module_2_ACAT_HOST_REMOVAL_Prompt
# AI提示词：生成 ACAT_HOST_REMOVAL Subworkflow

## 角色定义
你是一名资深Nextflow Pipeline Engineer，精通nf-core规范和ATAC-seq数据分析流程设计。

## 任务描述
根据以下规范，生成完整的 `ACAT_HOST_REMOVAL` subworkflow代码。

---

## 模块基本信息

| 属性 | 值 |
|------|-----|
| 模块ID | 2 |
| 模块名称 | ACAT_HOST_REMOVAL |
| 功能描述 | 过滤掉比对到宿主基因组的reads，确保只有比对到目标基因组的reads被保留；Picard MarkDuplicates标记或删除PCR重复 |

## CSV来源Stage
- 3. Alignment (Choice of aligner)
- 4. Mark Duplicates

---

## TAKE - 输入通道要求

### ch_trimmed_reads
- **格式**: `[ val(meta), [ path(read1), path(read2) ] ]`
- **来源**: ACAT_QC_PROCESS.out.trimmed_reads
- **必需**: 是

### ch_genome_fasta
- **格式**: `[ val(meta), path(genome.fa) ]`
- **描述**: 参考基因组FASTA文件
- **必需**: 是

### ch_genome_index
- **格式**: `[ val(meta), path(index) ]`
- **描述**: 预构建的比对索引（根据aligner不同：BWA/Bowtie2/Chromap/STAR）
- **必需**: 是

---

## MAIN - 处理步骤要求

### Step 3: Alignment (Choice of aligner)

**分支选择逻辑**: 根据 `params.aligner` 参数选择工具

#### 3a. BWA mem
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| threads | Threads | Integer | 8 | `-t 8` | 序列比对多线程支持 |
| M | Mark Split | Boolean | True | `-M` | 将较短的分裂比对片段标记为次要比对 |

#### 3b. Bowtie2
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| threads | Threads | Integer | 8 | `-p 8` | Bowtie2比对线程数 |

#### 3c. Chromap
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| threads | Threads | Integer | 4 | `-t 4` | Chromap比对线程数 |

#### 3d. STAR
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| threads | Threads | Integer | 8 | `--runThreadN 8` | STAR比对线程数 |

**公共后处理**: SAMTOOLS_SORT → SAMTOOLS_INDEX → SAMTOOLS_FLAGSTAT

**输出文件**: `*.bam`, `*.bam.bai`

### Step 4: Mark Duplicates (Picard MarkDuplicates)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| VALIDATION_STRINGENCY | Validation Stringency | String | SILENT | `VALIDATION_STRINGENCY=SILENT` | 设置比对文件验证的严苛程度 |
| REMOVE_DUPLICATES | Remove Duplicates | Boolean | False | `REMOVE_DUPLICATES=false` | 是否在输出文件中直接删除PCR重复 |

**输出文件**: `*_markdup.bam`, `*_metrics.txt`

---

## EMIT - 输出通道要求

| emit名称 | 格式 | 来源 | 描述 |
|----------|------|------|------|
| bam_sorted | `[val(meta), path(*.sorted.bam)]` | SAMTOOLS_SORT.out.bam | 排序后BAM |
| bai | `[val(meta), path(*.bam.bai)]` | SAMTOOLS_INDEX.out.bai | BAM索引 |
| markdup_bam | `[val(meta), path(*_markdup.bam)]` | PICARD_MARKDUPLICATES.out.bam | 标记重复后BAM |
| markdup_metrics | `[val(meta), path(*_metrics.txt)]` | PICARD_MARKDUPLICATES.out.metrics | 重复统计 |
| flagstat | `[val(meta), path(*.flagstat)]` | SAMTOOLS_FLAGSTAT.out.flagstat | 比对统计 |
| versions | `[path(versions.yml)]` | ch_versions | 版本信息 |

---

## 错误防护要求

### 输入验证
1. 验证params.aligner在['bwa','bowtie2','chromap','star']范围内
2. 验证索引文件与选择的aligner类型匹配
3. 验证基因组FASTA文件存在且非空

### 运行时检查
4. 若比对率<50%，输出WARNING
5. 验证输出BAM文件可被samtools正常读取
6. 若PCR重复率>80%，输出WARNING

### 错误回退机制
- Aligner参数无效时终止并提示有效选项
- BAM文件损坏时重试最多2次
- 记录详细的比对统计日志

---

## 输出目录结构要求
results/02_host_removal/
├── alignment/
│   ├── {sample_id}.sorted.bam
│   ├── {sample_id}.sorted.bam.bai
│   ├── {sample_id}.flagstat
│   └── {sample_id}.idxstats
└── markdup/
├── {sample_id}.markdup.bam
├── {sample_id}.markdup.bam.bai
└── {sample_id}.markdup_metrics.txt

---

## 依赖关系

- **上游**: ACAT_QC_PROCESS
- **下游**: ACAT_Merge_Libraries
# Module_3_ACAT_Merge_Libraries_Prompt
# AI提示词：生成 ACAT_Merge_Libraries Subworkflow

## 角色定义
你是一名资深Nextflow Pipeline Engineer，精通nf-core规范和ATAC-seq数据分析流程设计。

## 任务描述
根据以下规范，生成完整的 `ACAT_Merge_Libraries` subworkflow代码。

---

## 模块基本信息

| 属性 | 值 |
|------|-----|
| 模块ID | 3 |
| 模块名称 | ACAT_Merge_Libraries |
| 功能描述 | 合并同一样本的多个文库；重新标记重复；多重过滤步骤剔除低质量reads |

## CSV来源Stage
- 5. Merge Libraries (same sample)
- 6. Re-mark Duplicates
- 7a. Filter: remove mitochondrial reads
- 7b. Filter: blacklisted regions
- 7c. Filter: remove duplicates
- 7d. Filter: keep primary alignments
- 7e. Filter: remove unmapped
- 7f. Filter: remove multi-mapping
- 7g. Filter: mismatches >4
- 7h. Filter: soft-clipped reads
- 7i. Filter: insert size >2kb
- 7j. Filter: discordant pairs (Pysam)
- 7k. Filter: both pair pass (Pysam)

---

## TAKE - 输入通道要求

### ch_markdup_bam
- **格式**: `[ val(meta), path(bam), path(bai) ]`
- **来源**: ACAT_HOST_REMOVAL.out.markdup_bam
- **meta必须包含**: id, single_end, sample_id, library
- **必需**: 是

### ch_blacklist
- **格式**: `[ path(blacklist.bed) ]`
- **描述**: ENCODE blacklist BED文件
- **必需**: 否（若为空则跳过7b步骤）

### ch_chrom_sizes
- **格式**: `[ path(chrom.sizes) ]`
- **描述**: 染色体大小文件
- **必需**: 是

---

## MAIN - 处理步骤要求

### Step 5: Merge Libraries (Picard MergeSamFiles)
**条件执行**: 仅当同一sample_id存在多个library时执行

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| VALIDATION_STRINGENCY | Validation Stringency | String | SILENT | `VALIDATION_STRINGENCY=SILENT` | 合并时验证严苛程度 |
| CREATE_INDEX | Create Index | Boolean | True | `CREATE_INDEX=true` | 是否自动创建BAM索引 |

### Step 6: Re-mark Duplicates (Picard MarkDuplicates)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| VALIDATION_STRINGENCY | Validation Stringency | String | SILENT | `VALIDATION_STRINGENCY=SILENT` | 重新标记重复时的验证严苛程度 |
| REMOVE_DUPLICATES | Remove Duplicates | Boolean | False | `REMOVE_DUPLICATES=false` | 是否删除重复 |

### Step 7a: Filter - remove mitochondrial reads (SAMtools view)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| exclude_chr | Mitochondrial Chromosome | String | chrM | `awk '$3!="chrM"'` | 需要移除的线粒体染色体名称 |

### Step 7b: Filter - blacklisted regions (BEDTools intersect)
**条件执行**: 仅当ch_blacklist非空时执行

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| v | Invert Match | Boolean | True | `-v` | 仅保留与黑名单无重叠的reads |

### Step 7c: Filter - remove duplicates (SAMtools view)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| F_exclude_dup | Flag Filter (Duplicates) | Integer | 1024 | `-F 1024` | 去除标记为重复的reads |

### Step 7d: Filter - keep primary alignments (SAMtools view)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| F_exclude_secondary | Flag Filter (Secondary) | Integer | 256 | `-F 256` | 排除次要比对 |

### Step 7e: Filter - remove unmapped (SAMtools view)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| F_exclude_unmapped | Flag Filter (Unmapped) | Integer | 4 | `-F 4` | 排除未比对reads |

### Step 7f: Filter - remove multi-mapping (SAMtools view)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| q | Min MAPQ | Integer | 1 | `-q 1` | 排除多比对reads (MAPQ=0) |

### Step 7g: Filter - mismatches >4 (BAMTools filter)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| max_mismatches | Max Mismatches | Integer | 4 | filter.json | 允许的每条read最大错配碱基数 |

### Step 7h: Filter - soft-clipped reads (BAMTools filter)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| max_softclip | Max Softclip | Integer | 2 | filter.json | 允许的最大软裁剪碱基数 |

### Step 7i: Filter - insert size >2kb (Pysam filter)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| insert_size | Max Insert Size | Integer | 2000 | pysam script | 最大插入片段长度 |

### Step 7j: Filter - discordant pairs (Pysam filter)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| require_FR | Require FR Orientation | Boolean | True | pysam script | 要求双端比到同一染色体且FR方向 |

### Step 7k: Filter - both pair pass (Pysam filter)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| require_both_pass | Require Both Pass | Boolean | True | pysam script | 要求成对的两端都通过过滤 |

---

## EMIT - 输出通道要求

| emit名称 | 格式 | 来源 | 描述 |
|----------|------|------|------|
| merged_bam | `[val(meta), path(*_merged.bam)]` | PICARD_MERGESAMFILES.out.bam | 合并后BAM |
| filtered_bam | `[val(meta), path(*_filtered.bam)]` | 最终过滤步骤输出 | 过滤后BAM |
| filtered_bai | `[val(meta), path(*_filtered.bam.bai)]` | SAMTOOLS_INDEX.out.bai | 过滤后BAM索引 |
| filter_stats | `[val(meta), path(*_filter_stats.json)]` | 自定义统计 | 各步骤过滤统计 |
| versions | `[path(versions.yml)]` | ch_versions | 版本信息 |

---

## 错误防护要求

### 输入验证
1. 验证输入BAM文件header存在且可读
2. 验证BAM和BAI文件配对正确
3. 若提供blacklist，验证为有效BED格式
4. 验证blacklist和BAM使用相同的染色体命名规则

### 运行时检查
5. 单文库样本跳过Step 5合并步骤
6. 每个过滤步骤后检查剩余reads数
7. 若总过滤率>90%，输出WARNING
8. 过滤后reads数为0时输出ERROR并终止

### 错误回退机制
- 按sample_id分组，单文库直接进入下一步
- 多文库合并失败时记录详细日志
- 累计过滤统计供后续QC分析

---

## 输出目录结构要求
results/03_merge_libraries/
├── merged/
│   └── {sample_id}.merged.bam
├── filtered/
│   ├── {sample_id}.filtered.bam
│   ├── {sample_id}.filtered.bam.bai
│   └── {sample_id}.filter_stats.json
└── logs/
└── {sample_id}_filter.log

---

## 依赖关系

- **上游**: ACAT_HOST_REMOVAL
- **下游**: ACAT_COMPLEXITYQC
# Module_4_ACAT_COMPLEXITYQC_Prompt
# AI提示词：生成 ACAT_COMPLEXITYQC Subworkflow

## 角色定义
你是一名资深Nextflow Pipeline Engineer，精通nf-core规范和ATAC-seq数据分析流程设计。

## 任务描述
根据以下规范，生成完整的 `ACAT_COMPLEXITYQC` subworkflow代码。

---

## 模块基本信息

| 属性 | 值 |
|------|-----|
| 模块ID | 4 |
| 模块名称 | ACAT_COMPLEXITYQC |
| 功能描述 | 库复杂度评估、bigWig生成、Peak Calling、注释、差异分析和QC报告 |

## CSV来源Stage
- 8. Complexity QC
- 9. Create normalized bigWig (scaled to 1M)
- 10. Gene-body meta-profile
- 11. Genome-wide enrichment (vs control)
- 12. Peak Calling
- 13. Annotate peaks
- 14. Consensus peakset
- 15. Count reads in consensus peaks
- 16. Differential accessibility
- 17. ATAC-seq QC report

---

## TAKE - 输入通道要求

### ch_filtered_bam
- **格式**: `[ val(meta), path(bam), path(bai) ]`
- **来源**: ACAT_Merge_Libraries.out.filtered_bam
- **必需**: 是

### ch_chrom_sizes
- **格式**: `[ path(chrom.sizes) ]`
- **必需**: 是

### ch_gene_bed
- **格式**: `[ path(genes.bed) ]`
- **描述**: 基因区域BED文件（用于meta-profile）
- **必需**: 是

### ch_genome_annotation
- **格式**: `[ path(gtf) ]` 或 基因组版本字符串
- **必需**: 是

### ch_blacklist
- **格式**: `[ path(blacklist.bed) ]`
- **必需**: 否

### ch_control_bam
- **格式**: `[ val(meta), path(bam) ]`
- **描述**: 对照样本BAM（用于enrichment分析）
- **必需**: 否

### ch_samplesheet
- **格式**: `[ path(samplesheet.csv) ]`
- **描述**: 样本分组信息（用于差异分析）
- **必需**: 是（Step 16需要）

---

## MAIN - 处理步骤要求

### Step 8: Complexity QC

#### Picard CollectAlignmentSummaryMetrics
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| (default) | - | - | - | `picard CollectAlignmentSummaryMetrics I=in.bam O=metrics.txt` | 库复杂度评估（默认参数） |

#### Preseq lc_extrap
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| step | Step Size | Integer | 10000 | `-step 10000` | 外推步长 |
| extrap | Max Extrapolate | Integer | 10000000 | `-extrap 10000000` | 最大外推reads数 |

### Step 9: Create normalized bigWig (BEDTools genomecov + bedGraphToBigWig)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| scale | Scale Factor | Float | 1.0 | `-scale 2.0` | 缩放因子 (常用 1e6 / mapped_reads) |
| clip | Clip | Boolean | False | - | 是否裁剪异常值 |

### Step 10: Gene-body meta-profile (deepTools)

#### computeMatrix
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| referencePoint | Reference Point | String | TSS | `--referencePoint TSS` | 锚定点 |

#### plotProfile
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| averageType | Average Method | String | mean | `--averageType mean` | 平均值计算方法 |

### Step 11: Genome-wide enrichment (deepTools bamCompare)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| scaleFactorsMethod | Scale Factors | String | - | `bamCompare -b1 treatment.bam -b2 control.bam` | 缩放因子方法 |

### Step 12: Peak Calling (MACS2 callpeak)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| gsize | Genome Size | String | hs | `-g hs` | 对应物种的有效基因组大小 |
| qvalue | Q-value Cutoff | Float | 0.05 | `-q 0.05` | 显著性富集的FDR筛选阈值 |
| nomodel | No Model | Boolean | True | `--nomodel` | 跳过MACS2内置模型步骤 |
| shift | Shift Size | Integer | -100 | `--shift -100` | 片段切除位置移动量 |
| extsize | Extension Size | Integer | 200 | `--extsize 200` | 从Tn5切割位点向外延伸片段大小 |

**输出**: `*.narrowPeak`, `*_peaks.xls`

### Step 13: Annotate peaks (HOMER annotatePeaks.pl)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| genome | Genome Version | String | hg38 | `annotatePeaks.pl peaks.bed hg38` | 用于映射基因特征的参考基因组版本 |

### Step 14: Consensus peakset (BEDTools merge)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| d | Max Distance | Integer | 0 | `-d 0` | 判断两个相邻Peak是否合并的最大允许间隔 |

### Step 15: Count reads in consensus peaks (featureCounts)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| p | Paired-End | Boolean | True | `-p` | 对输入的BAM文件以双端配对片段模式计数 |
| format | Annotation Format | String | SAF | `-F SAF` | 输入注释文件的格式 |

### Step 16: Differential accessibility (DESeq2/DiffBind)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| padj | Adjusted P-value | Float | 0.05 | `R: results(dds, alpha=0.05)` | 多重假设检验校正后的显著性水平阈值 |

### Step 17: ATAC-seq QC report (ataqv)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| organism | Organism | String | hg38 | `ataqv --organism hg38` | 指定比对物种名；用于载入TSS基因组区间 |

---

## EMIT - 输出通道要求
| emit名称 | 格式 | 来源 | 描述 |
|----------|------|------|------|
| complexity_metrics | `[val(meta), path(*_metrics.txt)]` | PICARD_COLLECTMETRICS.out.metrics | 复杂度指标 |
| preseq_curve | `[val(meta), path(*_lc_extrap.txt)]` | PRESEQ.out.curve | 预测曲线 |
| bigwig | `[val(meta), path(*.bw)]` | BEDGRAPHTOBIGWIG.out.bigwig | 归一化bigWig |
| metaprofile | `[val(meta), path(*_profile.png)]` | DEEPTOOLS_PLOTPROFILE.out.plot | 基因体meta-profile图 |
| enrichment_bw | `[val(meta), path(*_enrichment.bw)]` | DEEPTOOLS_BAMCOMPARE.out.bigwig | 富集bigWig |
| peaks | `[val(meta), path(*.narrowPeak)]` | MACS2_CALLPEAK.out.peaks | Peak文件 |
| peaks_annotated | `[val(meta), path(*_annotated.txt)]` | HOMER_ANNOTATEPEAKS.out.annotated | 注释后的Peak |
| consensus_peaks | `[path(consensus_peaks.bed)]` | BEDTOOLS_MERGE.out.bed | 共识Peak集 |
| counts | `[path(counts.txt)]` | FEATURECOUNTS.out.counts | Peak区域计数矩阵 |
| diff_results | `[path(differential_results.csv)]` | DESEQ2.out.results | 差异分析结果 |
| qc_report | `[val(meta), path(*_ataqv.json)]` | ATAQV.out.json | QC报告JSON |
| qc_html | `[path(ataqv_report.html)]` | ATAQV.out.html | QC报告HTML |
| versions | `[path(versions.yml)]` | ch_versions | 版本信息 |
---
## 错误防护要求
### 输入验证
1. 验证filtered_bam文件存在且非空
2. 验证BAM索引文件与BAM配对正确
3. 验证gene_bed文件格式正确（至少6列）
4. 验证samplesheet包含必需列（sample, group等）
### 运行时检查
5. Peak数量检查：若Peak数量<100，输出WARNING
6. 若Peak数量为0，输出ERROR并终止
7. 差异分析前验证至少有2个分组且每组至少2个样本
8. bigWig生成后验证文件格式有效
### 错误回退机制
- MACS2失败时记录详细日志并尝试调整参数重试
- 差异分析样本不足时跳过Step 16并输出WARNING
- 对照样本缺失时跳过Step 11
- 各步骤独立失败不影响其他步骤继续执行（使用errorStrategy 'ignore'或'finish'）
---
## 输出目录结构要求
results/04_complexity_qc/
├── complexity/
│   ├── {sample_id}_alignment_metrics.txt
│   └── {sample_id}_lc_extrap.txt
├── bigwig/
│   └── {sample_id}.bw
├── metaprofile/
│   ├── {sample_id}_matrix.gz
│   └── {sample_id}_profile.png
├── enrichment/
│   └── {sample_id}_vs_control.bw
├── peaks/
│   ├── {sample_id}_peaks.narrowPeak
│   ├── {sample_id}_peaks.xls
│   └── {sample_id}_summits.bed
├── annotation/
│   └── {sample_id}_peaks_annotated.txt
├── consensus/
│   ├── consensus_peaks.bed
│   └── consensus_peaks.saf
├── counts/
│   ├── counts.txt
│   └── counts.txt.summary
├── differential/
│   ├── differential_results.csv
│   ├── pca_plot.png
│   └── ma_plot.png
└── qc_report/
├── {sample_id}_ataqv.json
└── ataqv_report.html

---

## 依赖关系

- **上游**: ACAT_Merge_Libraries
- **下游**: ACAT_Merge_Samples, ACAT_VISUALIZATION
# Module_5_ACAT_Merge_Samples_Prompt
# AI提示词：生成 ACAT_Merge_Samples Subworkflow

## 角色定义
你是一名资深Nextflow Pipeline Engineer，精通nf-core规范和ATAC-seq数据分析流程设计。

## 任务描述
根据以下规范，生成完整的 `ACAT_Merge_Samples` subworkflow代码。

---

## 模块基本信息

| 属性 | 值 |
|------|-----|
| 模块ID | 5 |
| 模块名称 | ACAT_Merge_Samples |
| 功能描述 | 合并同一条件/分组下的多个重复样本BAM文件；重新标记并移除重复；生成合并后的归一化bigWig |

## CSV来源Stage
- 18. Merge filtered alignments across replicates
- 19. Re-mark duplicates (after merge)
- 20. Remove duplicate reads (SAMtools)
- 21. Create normalized bigWig (merged replicates)

---

## TAKE - 输入通道要求

### ch_filtered_bam
- **格式**: `[ val(meta), path(bam), path(bai) ]`
- **来源**: ACAT_Merge_Libraries.out.filtered_bam
- **meta必须包含**: 
  - id (String): 样本唯一标识符
  - sample_id (String): 样本ID
  - group (String): 分组/条件标识（用于合并依据）
  - replicate (String/Integer): 重复编号
- **必需**: 是

### ch_chrom_sizes
- **格式**: `[ path(chrom.sizes) ]`
- **描述**: 染色体大小文件（bigWig生成需要）
- **必需**: 是

### ch_samplesheet
- **格式**: `[ path(samplesheet.csv) ]`
- **描述**: 样本分组信息表
- **必需**: 是

---

## MAIN - 处理步骤要求

### Step 18: Merge filtered alignments across replicates (SAMtools merge)

**条件执行**: 仅当同一group存在多个replicate时执行

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| threads | Threads | Integer | 4 | `-@ 4` | 合并操作的线程数 |
| force_overwrite | Force Overwrite | Boolean | True | `-f` | 强制覆盖已存在的输出文件 |

**分组逻辑**:
- 按meta.group字段分组
- 单replicate的group跳过合并，直接进入下一步
- 多replicate的group执行合并

**输出**: `{group}_merged.bam`

### Step 19: Re-mark duplicates after merge (Picard MarkDuplicates)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| VALIDATION_STRINGENCY | Validation Stringency | String | SILENT | `VALIDATION_STRINGENCY=SILENT` | 验证严苛程度 |
| REMOVE_DUPLICATES | Remove Duplicates | Boolean | False | `REMOVE_DUPLICATES=false` | 是否在此步骤直接删除重复（否，仅标记） |
| ASSUME_SORTED | Assume Sorted | Boolean | True | `ASSUME_SORTED=true` | 假设输入已排序 |

**输出**: `{group}_merged_markdup.bam`, `{group}_merged_markdup_metrics.txt`

### Step 20: Remove duplicate reads (SAMtools view)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| F_flag | Exclude Flag | Integer | 1024 | `-F 1024` | 排除标记为重复的reads |
| f_flag | Require Flag | Integer | 2 | `-f 2` | 仅保留properly paired的reads |
| threads | Threads | Integer | 4 | `-@ 4` | 线程数 |

**后处理**:
- SAMTOOLS_SORT: 排序
- SAMTOOLS_INDEX: 创建索引
- SAMTOOLS_FLAGSTAT: 统计

**输出**: `{group}_merged_dedup.bam`, `{group}_merged_dedup.bam.bai`

### Step 21: Create normalized bigWig for merged replicates (BEDTools + bedGraphToBigWig)

| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| scale | Scale Factor | String | 1M_normalized | `-scale $scale_factor` | 缩放因子，默认归一化到1M reads |
| bg | BedGraph Output | Boolean | True | `-bg` | 输出bedGraph格式 |
| split | Split by Strand | Boolean | False | `-split` | 是否按链分开 |

**计算逻辑**:
scale_factor = 1000000 / total_mapped_reads

**输出**: `{group}_merged.bw`

---

## EMIT - 输出通道要求

| emit名称 | 格式 | 来源 | 描述 |
|----------|------|------|------|
| merged_bam | `[val(meta), path(*_merged.bam)]` | SAMTOOLS_MERGE.out.bam | 合并后的BAM（未去重） |
| markdup_bam | `[val(meta), path(*_markdup.bam)]` | PICARD_MARKDUPLICATES.out.bam | 标记重复后的BAM |
| markdup_metrics | `[val(meta), path(*_markdup_metrics.txt)]` | PICARD_MARKDUPLICATES.out.metrics | 重复标记指标 |
| dedup_bam | `[val(meta), path(*_dedup.bam)]` | SAMTOOLS_VIEW.out.bam | 去重后的BAM |
| dedup_bai | `[val(meta), path(*_dedup.bam.bai)]` | SAMTOOLS_INDEX.out.bai | 去重BAM索引 |
| flagstat | `[val(meta), path(*.flagstat)]` | SAMTOOLS_FLAGSTAT.out.flagstat | 合并后统计 |
| bigwig | `[val(meta), path(*.bw)]` | BEDGRAPHTOBIGWIG.out.bigwig | 归一化bigWig |
| versions | `[path(versions.yml)]` | ch_versions | 版本信息 |

---

## 错误防护要求

### 输入验证
1. 验证所有输入BAM文件存在且非空
2. 验证所有BAM文件具有一致的header（相同参考基因组）
3. 验证meta.group字段存在
4. 验证chrom.sizes文件格式正确

### 运行时检查
5. 合并前检查同一group的BAM文件数量
6. 单replicate时跳过合并，直接标记（输出日志说明）
7. 合并后BAM验证：检查header完整性
8. 去重后reads数量检查：若<10000，输出WARNING
9. bigWig生成后验证文件大小>0

### 错误回退机制
```groovy
// 分组逻辑
ch_filtered_bam
    .map { meta, bam, bai -> 
        def group_key = meta.group ?: meta.sample_id
        return [group_key, meta, bam, bai]
    }
    .groupTuple(by: 0)
    .branch {
        single: it[1].size() == 1    // 单replicate
        multiple: it[1].size() > 1   // 多replicate
    }
    .set { ch_grouped }

// 单replicate跳过合并
ch_grouped.single
    .map { group, metas, bams, bais ->
        log.info "INFO: Single replicate for group ${group}, skipping merge"
        return [metas[0], bams[0], bais[0]]
    }
    .set { ch_skip_merge }

// 多replicate执行合并
ch_grouped.multiple
    .map { group, metas, bams, bais ->
        def merged_meta = [
            id: "${group}_merged",
            group: group,
            replicates: metas.collect { it.replicate },
            sample_count: metas.size()
        ]
        return [merged_meta, bams]
    }
    .set { ch_to_merge }
```
// 
### 错误策略
1. SAMtools merge失败：检查磁盘空间，重试最多2次
2. Picard MarkDuplicates内存不足：增加JVM heap并重试
3. bigWig生成失败：验证bedGraph中间文件，记录详细日志
### 输出目录要求
results/05_merge_samples/
├── merged/
│   ├── {group}_merged.bam
│   └── {group}_merged.bam.bai
├── markdup/
│   ├── {group}_merged_markdup.bam
│   ├── {group}_merged_markdup.bam.bai
│   └── {group}_merged_markdup_metrics.txt
├── dedup/
│   ├── {group}_merged_dedup.bam
│   ├── {group}_merged_dedup.bam.bai
│   └── {group}_merged_dedup.flagstat
├── bigwig/
│   └── {group}_merged.bw
└── logs/
    ├── merge/
    │   └── {group}_merge.log
    └── markdup/
        └── {group}_markdup.log
### 依赖关系
上游: ACAT_Merge_Libraries
下游: ACAT_DIFFERENTIAL

---

# 📄 Module_6_ACAT_DIFFERENTIAL_Prompt

# AI提示词：生成 ACAT_DIFFERENTIAL Subworkflow

## 角色定义
你是一名资深Nextflow Pipeline Engineer，精通nf-core规范和ATAC-seq数据分析流程设计。

## 任务描述
根据以下规范，生成完整的 `ACAT_DIFFERENTIAL` subworkflow代码，包括main.nf和meta.yml文件。

---

## 模块基本信息

| 属性 | 值 |
|------|-----|
| 模块ID | 6 |
| 模块名称 | ACAT_DIFFERENTIAL |
| 功能描述 | 对合并后的样本进行Peak Calling、注释、构建共识Peak集、计数和差异可及性分析 |

## CSV来源Stage
- 22. Call peaks (merged replicates)
- 23. Annotate peaks (merged)
- 24. Consensus peakset (merged)
- 25. Count reads (merged)
- 26. Differential accessibility (merged)

---

## TAKE - 输入通道要求

### ch_merged_bam
- **格式**: `[ val(meta), path(bam), path(bai) ]`
- **来源**: ACAT_Merge_Samples.out.dedup_bam + dedup_bai
- **meta必须包含字段**:
  - id (String, 必需): 合并样本标识符（如 group_merged）
  - group (String, 必需): 分组/条件标识
- **必需**: 是

### ch_chrom_sizes
- **格式**: `[ path(chrom.sizes) ]`
- **描述**: 染色体大小文件
- **必需**: 是

### ch_genome_annotation
- **格式**: `[ path(gtf) ]` 或基因组版本字符串（如 "hg38"）
- **描述**: 基因注释文件或基因组版本
- **必需**: 是

### ch_blacklist
- **格式**: `[ path(blacklist.bed) ]`
- **描述**: ENCODE blacklist BED文件
- **必需**: 否（若为空则跳过blacklist过滤）

### ch_samplesheet
- **格式**: `[ path(samplesheet.csv) ]`
- **描述**: 样本分组信息（包含group, condition等列）
- **必需**: 是

### ch_comparison
- **格式**: `[ path(comparison.csv) ]`
- **描述**: 差异分析比较对定义，格式包含contrast, treatment, control列
- **必需**: 是（Step 26需要）

---

## MAIN - 处理步骤要求

### Step 22: Call peaks (merged replicates)

**工具**: MACS2 callpeak

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| gsize | Genome Size | String | hs | `-g hs` | 对应物种的有效基因组大小（hs/mm/ce/dm或具体数值） |
| qvalue | Q-value Cutoff | Float | 0.05 | `-q 0.05` | 显著性富集的FDR筛选阈值 |
| nomodel | No Model | Boolean | True | `--nomodel` | 跳过MACS2内置片段大小建模 |
| shift | Shift Size | Integer | -100 | `--shift -100` | ATAC-seq标准位移参数 |
| extsize | Extension Size | Integer | 200 | `--extsize 200` | 从Tn5切割位点向外延伸片段大小 |
| keep_dup | Keep Duplicates | String | all | `--keep-dup all` | 保留所有reads（已在上游去重） |
| call_summits | Call Summits | Boolean | True | `--call-summits` | 调用Peak summit位置 |

**输出文件**: `*_peaks.narrowPeak`, `*_peaks.xls`, `*_summits.bed`

### Step 23: Annotate peaks (merged)

**工具**: HOMER annotatePeaks.pl

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| genome | Genome Version | String | hg38 | `annotatePeaks.pl peaks.bed hg38` | 用于映射基因特征的参考基因组版本 |
| gtf | Custom GTF | Path | null | `-gtf custom.gtf` | 自定义GTF注释文件（可选） |
| annStats | Annotation Stats | Boolean | True | `-annStats` | 输出注释统计信息 |

**输出文件**: `*_annotated.txt`, `*_annotation_stats.txt`

### Step 24: Consensus peakset (merged)

**工具**: BEDTools merge

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| d | Max Distance | Integer | 0 | `-d 0` | 判断两个相邻Peak是否合并的最大允许间隔 |
| min_overlap | Min Overlap | Integer | 1 | 自定义脚本 | Peak需要在至少N个样本中出现 |

**输出文件**: `consensus_peaks.bed`, `consensus_peaks.saf`

### Step 25: Count reads (merged)

**工具**: featureCounts

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| p | Paired-End | Boolean | True | `-p` | 对输入的BAM文件以双端配对片段模式计数 |
| B | Both Ends Mapped | Boolean | True | `-B` | 仅计数双端都比对的fragments |
| C | Chimeric Fragments | Boolean | True | `-C` | 不计数嵌合fragments |
| format | Annotation Format | String | SAF | `-F SAF` | 输入注释文件的格式 |
| threads | Threads | Integer | 4 | `-T 4` | 线程数 |

**输出文件**: `consensus_counts.txt`, `consensus_counts.txt.summary`

### Step 26: Differential accessibility (merged)

**工具**: DESeq2 或 DiffBind（根据params.diff_tool选择）

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| padj | Adjusted P-value | Float | 0.05 | `R: results(dds, alpha=0.05)` | 多重假设检验校正后的显著性水平阈值 |
| lfc_threshold | Log2FC Threshold | Float | 0 | R script | Log2 Fold Change筛选阈值 |
| shrinkage | LFC Shrinkage | String | apeglm | R script | LFC收缩方法 |

**输出文件**: `*_differential_results.csv`, `*_ma_plot.png`, `*_volcano_plot.png`, `*_pca_plot.png`

---

## EMIT - 输出通道要求

| emit名称 | 格式 | 来源 | 描述 |
|----------|------|------|------|
| peaks | `[val(meta), path(*_peaks.narrowPeak)]` | MACS2_CALLPEAK.out.peaks | 合并样本Peak文件 |
| peaks_xls | `[val(meta), path(*_peaks.xls)]` | MACS2_CALLPEAK.out.xls | Peak统计Excel |
| summits | `[val(meta), path(*_summits.bed)]` | MACS2_CALLPEAK.out.summits | Peak summit位置 |
| peaks_annotated | `[val(meta), path(*_annotated.txt)]` | HOMER_ANNOTATEPEAKS.out.annotated | 注释后的Peak |
| annotation_stats | `[val(meta), path(*_annotation_stats.txt)]` | HOMER_ANNOTATEPEAKS.out.stats | 注释统计 |
| consensus_peaks | `[path(consensus_peaks.bed)]` | BEDTOOLS_MERGE.out.bed | 共识Peak集 |
| consensus_saf | `[path(consensus_peaks.saf)]` | 自定义转换 | SAF格式Peak集 |
| counts | `[path(consensus_counts.txt)]` | FEATURECOUNTS.out.counts | Peak区域计数矩阵 |
| counts_summary | `[path(consensus_counts.txt.summary)]` | FEATURECOUNTS.out.summary | 计数统计 |
| diff_results | `[val(contrast), path(*_differential_results.csv)]` | DESEQ2.out.results | 差异分析结果 |
| diff_sig_peaks | `[val(contrast), path(*_significant_peaks.bed)]` | DESEQ2.out.sig_peaks | 显著差异Peak |
| ma_plot | `[val(contrast), path(*_ma_plot.png)]` | DESEQ2.out.ma_plot | MA图 |
| volcano_plot | `[val(contrast), path(*_volcano_plot.png)]` | DESEQ2.out.volcano | 火山图 |
| pca_plot | `[path(pca_plot.png)]` | DESEQ2.out.pca | PCA图 |
| versions | `[path(versions.yml)]` | ch_versions | 软件版本信息 |

---

## 错误防护要求

### 输入验证
1. 验证所有merged BAM文件存在且size > 0
2. 验证BAM和BAI文件配对正确（文件名匹配）
3. 验证samplesheet.csv包含必需列（sample, group）
4. 验证comparison.csv格式正确且包含contrast, treatment, control列
5. 验证comparison中定义的组名在samplesheet中存在
6. 若提供blacklist，验证为有效BED格式（至少3列）

### 运行时检查
7. Peak Calling后检查Peak数量：若Peak数量 < 100，输出WARNING
8. 若Peak数量为0，输出ERROR并终止后续步骤
9. Consensus Peak生成后验证至少有1个Peak
10. 差异分析前验证每组至少有2个样本
11. 若所有比较对均无显著差异Peak（padj < 阈值），输出WARNING

### 错误回退机制
- 使用errorStrategy 'retry'，maxRetries 2
- 捕获常见退出码 [143,137,104,134,139] 进行重试
- MACS2失败时记录详细日志，尝试调整qvalue参数重试
- HOMER注释失败时检查基因组版本是否正确
- featureCounts失败时验证BAM文件完整性
- DESeq2失败时检查样本数量和分组设计
- 比较对验证失败时输出明确错误信息指示缺失的组名

---

## 输出目录结构要求
results/06_differential/
├── peaks/
│   ├── {group}_merged_peaks.narrowPeak
│   ├── {group}_merged_peaks.xls
│   └── {group}_merged_summits.bed
├── annotation/
│   ├── {group}_merged_peaks_annotated.txt
│   └── {group}_merged_annotation_stats.txt
├── consensus/
│   ├── consensus_peaks.bed
│   └── consensus_peaks.saf
├── counts/
│   ├── consensus_counts.txt
│   └── consensus_counts.txt.summary
├── differential/
│   ├── {contrast}/
│   │   ├── {contrast}_differential_results.csv
│   │   ├── {contrast}_significant_peaks.bed
│   │   ├── {contrast}_ma_plot.png
│   │   ├── {contrast}_volcano_plot.png
│   │   └── {contrast}_heatmap.png
│   └── pca_plot.png
└── logs/
├── macs2/
│   └── {group}_macs2.log
├── homer/
│   └── {group}_homer.log
└── deseq2/
└── {contrast}_deseq2.log

---

## workflow-definition.json 生成要求

请为本模块生成workflow-definition.json文件，需包含以下结构：

### 顶层结构
- module_id: "ACAT_DIFFERENTIAL"
- module_name: "Differential Analysis (Merged Samples)"
- version: "1.0.0"
- description: 模块功能描述
- nodes: 节点数组（每个Step一个节点）
- edges: 连接数组（定义节点间数据流）

### 每个节点(node)需包含
- node_id: 唯一节点标识
- node_type: "tool"
- ref_id: 对应nf-core module名称
- label: 节点显示名称
- enabled: true
- position: { x, y } 坐标
- context: 包含stage、stage_number、order、entry_file
- params: 参数数组，每个参数包含name, label_zh, label_en, type, required, default, options(若有), advanced, description, nf_param, cli_flag
- input_bindings: 输入绑定数组，定义source_type, source_ref, source_port
- outputs: 输出数组，定义name, pattern, description

### 节点列表
1. macs2_merged (Step 22)
2. homer_annotate_merged (Step 23)
3. consensus_peaks_merged (Step 24)
4. featurecounts_merged (Step 25)
5. deseq2_merged (Step 26)

### edges定义要求
定义节点间的数据流向，包含source, target, source_port, target_port

---

## 依赖关系

- **上游**: ACAT_Merge_Samples
- **下游**: ACAT_VISUALIZATION
# Module_7_ACAT_VISUALIZATION_Prompt
# AI提示词：生成 ACAT_VISUALIZATION Subworkflow

## 角色定义
你是一名资深Nextflow Pipeline Engineer，精通nf-core规范和ATAC-seq数据分析流程设计。

## 任务描述
根据以下规范，生成完整的 `ACAT_VISUALIZATION` subworkflow代码，包括main.nf和meta.yml文件。

---

## 模块基本信息

| 属性 | 值 |
|------|-----|
| 模块ID | 7 |
| 模块名称 | ACAT_VISUALIZATION |
| 功能描述 | 生成IGV会话文件用于基因组浏览器可视化；汇总所有QC指标生成交互式MultiQC报告 |

## CSV来源Stage
- 27. IGV session file
- 28. Present QC results (MultiQC)

---

## TAKE - 输入通道要求

### ch_bam_files
- **格式**: `[ val(meta), path(bam), path(bai) ]`
- **来源**: 多个上游模块的BAM文件（filtered/merged/dedup）
- **meta必须包含字段**:
  - id (String, 必需): 样本/组标识符
  - type (String, 可选): BAM类型标识（filtered/merged/dedup）
- **描述**: 用于IGV展示的BAM文件集合
- **必需**: 是

### ch_bigwig_files
- **格式**: `[ val(meta), path(bw) ]`
- **来源**: ACAT_COMPLEXITYQC.out.bigwig 和 ACAT_Merge_Samples.out.bigwig
- **描述**: 归一化bigWig信号轨迹文件
- **必需**: 是

### ch_peak_files
- **格式**: `[ val(meta), path(narrowPeak) ]`
- **来源**: ACAT_COMPLEXITYQC.out.peaks 和 ACAT_DIFFERENTIAL.out.peaks
- **描述**: Peak文件用于IGV展示
- **必需**: 是

### ch_genome_fasta
- **格式**: `[ val(meta), path(genome.fa) ]`
- **描述**: 参考基因组FASTA文件
- **必需**: 是

### ch_fastqc_reports
- **格式**: `[ val(meta), path(*_fastqc.zip) ]`
- **来源**: ACAT_QC_PROCESS.out.fastqc_zip
- **描述**: FastQC报告文件
- **必需**: 是

### ch_trim_reports
- **格式**: `[ val(meta), path(*_trimming_report.txt) ]`
- **来源**: ACAT_QC_PROCESS.out.trim_report
- **描述**: Trim Galore修剪报告
- **必需**: 是

### ch_alignment_metrics
- **格式**: `[ val(meta), path(*_metrics.txt) ]`
- **来源**: ACAT_HOST_REMOVAL.out.markdup_metrics
- **描述**: Picard比对指标
- **必需**: 是

### ch_complexity_metrics
- **格式**: `[ val(meta), path(*_metrics.txt) ]`
- **来源**: ACAT_COMPLEXITYQC.out.complexity_metrics
- **描述**: 库复杂度指标
- **必需**: 是

### ch_preseq_data
- **格式**: `[ val(meta), path(*_lc_extrap.txt) ]`
- **来源**: ACAT_COMPLEXITYQC.out.preseq_curve
- **描述**: Preseq库复杂度预测数据
- **必需**: 是

### ch_flagstat_reports
- **格式**: `[ val(meta), path(*.flagstat) ]`
- **来源**: ACAT_HOST_REMOVAL.out.flagstat
- **描述**: SAMtools flagstat统计
- **必需**: 是

### ch_macs2_logs
- **格式**: `[ val(meta), path(*_peaks.xls) ]`
- **来源**: ACAT_COMPLEXITYQC.out.peaks 和 ACAT_DIFFERENTIAL.out.peaks_xls
- **描述**: MACS2 peak calling日志
- **必需**: 是

### ch_ataqv_reports
- **格式**: `[ val(meta), path(*_ataqv.json) ]`
- **来源**: ACAT_COMPLEXITYQC.out.qc_report
- **描述**: ATAQV质控报告
- **必需**: 否（若无则跳过ATAQV汇总）

### ch_featurecounts_summary
- **格式**: `[ path(*.summary) ]`
- **来源**: ACAT_DIFFERENTIAL.out.counts_summary
- **描述**: featureCounts统计摘要
- **必需**: 是

### ch_deseq2_logs
- **格式**: `[ path(*_deseq2.log) ]`
- **来源**: ACAT_DIFFERENTIAL差异分析日志
- **描述**: DESeq2分析日志
- **必需**: 否

### ch_software_versions
- **格式**: `[ path(versions.yml) ]`
- **来源**: 所有上游模块的versions通道合并
- **描述**: 软件版本信息汇总
- **必需**: 是

---

## MAIN - 处理步骤要求

### Step 27: IGV session file

**工具**: 自定义脚本（Python/Groovy）

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| genome_build | Genome Build | String | hg38 | 脚本参数 | IGV参考基因组版本标识 |
| path_prefix | Path Prefix | String | ./ | 脚本参数 | 文件路径前缀（相对/绝对路径） |
| include_bam | Include BAM | Boolean | True | 脚本参数 | 是否包含BAM轨迹 |
| include_bigwig | Include BigWig | Boolean | True | 脚本参数 | 是否包含bigWig信号轨迹 |
| include_peaks | Include Peaks | Boolean | True | 脚本参数 | 是否包含Peak轨迹 |
| track_height | Track Height | Integer | 50 | 脚本参数 | 默认轨迹高度（像素） |
| color_by_group | Color by Group | Boolean | True | 脚本参数 | 是否按分组着色 |

**输出文件**: `igv_session.xml`

**IGV Session XML结构要求**:
- 包含参考基因组定义
- 按样本/分组组织轨迹
- BAM轨迹配置（显示覆盖度）
- bigWig轨迹配置（信号强度）
- Peak轨迹配置（BED格式）
- 支持自定义颜色方案

### Step 28: Present QC results (MultiQC)

**工具**: MultiQC

**参数要求** (从CSV提取):
| Name | Label | Type | Default | CLI | Description |
|------|-------|------|---------|-----|-------------|
| title | Report Title | String | ATAC-seq Analysis Report | `--title "ATAC-seq Analysis Report"` | 报告标题 |
| comment | Report Comment | String | null | `--comment "..."` | 报告注释说明 |
| config | Custom Config | Path | null | `--config custom_config.yaml` | 自定义MultiQC配置文件 |
| filename | Output Filename | String | multiqc_report | `--filename multiqc_report` | 输出文件名（不含扩展名） |
| outdir | Output Directory | String | . | `--outdir .` | 输出目录 |
| flat | Flat Output | Boolean | False | `--flat` | 是否输出扁平化目录结构 |
| export | Export Plots | Boolean | True | `--export` | 是否导出静态图片 |
| data_format | Data Format | String | tsv | `--data-format tsv` | 数据输出格式 |
| zip_data | Zip Data Files | Boolean | True | `--zip-data-dir` | 是否压缩数据文件 |
| force | Force Overwrite | Boolean | True | `--force` | 强制覆盖已存在文件 |
| verbose | Verbose Mode | Boolean | False | `--verbose` | 详细日志输出 |

**输出文件**: `multiqc_report.html`, `multiqc_data/`, `multiqc_plots/`

**MultiQC模块支持要求**:
- FastQC
- Trim Galore / Cutadapt
- SAMtools (flagstat, idxstats, stats)
- Picard (MarkDuplicates, CollectAlignmentSummaryMetrics)
- Preseq
- MACS2
- featureCounts
- DESeq2 (若有自定义模块)
- ATAQV (若有自定义模块)
- 软件版本汇总

---

## EMIT - 输出通道要求

| emit名称 | 格式 | 来源 | 描述 |
|----------|------|------|------|
| igv_session | `[path(igv_session.xml)]` | IGV_SESSION.out.xml | IGV会话文件 |
| multiqc_report | `[path(multiqc_report.html)]` | MULTIQC.out.report | MultiQC HTML报告 |
| multiqc_data | `[path(multiqc_data/)]` | MULTIQC.out.data | MultiQC数据目录 |
| multiqc_plots | `[path(multiqc_plots/)]` | MULTIQC.out.plots | MultiQC图片目录 |
| versions | `[path(versions.yml)]` | ch_versions | 软件版本信息 |

---

## 错误防护要求

### 输入验证
1. 验证至少有一个BAM文件输入用于IGV session生成
2. 验证genome_build参数为有效的IGV基因组标识
3. 验证所有输入文件路径存在且可读
4. 验证FastQC ZIP文件格式正确（可解压）
5. 验证versions.yml文件格式正确（有效YAML）

### 运行时检查
6. IGV session生成后验证XML格式有效
7. 检查MultiQC识别的模块数量，若<3输出WARNING
8. 验证MultiQC HTML报告文件大小>0
9. 检查是否所有预期的QC模块都被MultiQC识别
10. 若某个QC模块数据缺失，记录WARNING但不终止

### 错误回退机制
- 使用errorStrategy 'retry'，maxRetries 2
- 捕获常见退出码 [143,137,104,134,139] 进行重试
- IGV session生成失败时输出空文件并记录WARNING
- MultiQC失败时尝试使用默认配置重试
- 单个QC报告缺失不影响整体MultiQC运行
- 提供降级方案：若MultiQC完全失败，生成简化的汇总报告

---

## 输出目录结构要求
results/07_visualization/
├── igv/
│   └── igv_session.xml
├── multiqc/
│   ├── multiqc_report.html
│   ├── multiqc_data/
│   │   ├── multiqc_data.json
│   │   ├── multiqc_sources.txt
│   │   ├── multiqc_fastqc.txt
│   │   ├── multiqc_trimgalore.txt
│   │   ├── multiqc_samtools_flagstat.txt
│   │   ├── multiqc_picard_markduplicates.txt
│   │   ├── multiqc_preseq.txt
│   │   ├── multiqc_macs2.txt
│   │   ├── multiqc_featurecounts.txt
│   │   └── multiqc_general_stats.txt
│   └── multiqc_plots/
│       ├── pdf/
│       ├── png/
│       └── svg/
├── software_versions/
│   └── software_versions.yml
└── logs/
├── igv_session.log
└── multiqc.log

---

## workflow-definition.json 生成要求

请为本模块生成workflow-definition.json文件，需包含以下结构：

### 顶层结构
- module_id: "ACAT_VISUALIZATION"
- module_name: "Visualization and QC Report"
- version: "1.0.0"
- description: 模块功能描述
- nodes: 节点数组（每个Step一个节点）
- edges: 连接数组（定义节点间数据流）

### 每个节点(node)需包含
- node_id: 唯一节点标识
- node_type: "tool"
- ref_id: 对应module名称
- label: 节点显示名称
- enabled: true
- position: { x, y } 坐标
- context: 包含stage、stage_number、order、entry_file
- params: 参数数组，每个参数包含name, label_zh, label_en, type, required, default, options(若有), advanced, description, nf_param, cli_flag
- input_bindings: 输入绑定数组，定义source_type, source_ref, source_port
- outputs: 输出数组，定义name, pattern, description

### 节点列表
1. igv_session (Step 27)
2. multiqc (Step 28)

### edges定义要求
定义节点间的数据流向以及从上游模块的输入连接

---

## 依赖关系

- **上游**: ACAT_QC_PROCESS, ACAT_HOST_REMOVAL, ACAT_Merge_Libraries, ACAT_COMPLEXITYQC, ACAT_Merge_Samples, ACAT_DIFFERENTIAL
- **下游**: 无（流程终点）

---

## 特殊说明

### MultiQC自定义配置建议
为ATAC-seq分析定制MultiQC配置，建议包含：
1. 自定义报告标题和描述
2. 模块显示顺序优化
3. 通用统计表列配置
4. 自定义颜色方案
5. ATAC-seq特定指标高亮（如TSS富集、FRiP等）

### IGV Session文件格式
IGV session XML应符合IGV官方格式规范，支持：
1. 本地文件路径和URL路径
2. 轨迹分组和排序
3. 自定义轨迹颜色和高度
4. 基因组区域书签
