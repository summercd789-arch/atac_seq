# ATACseq Workflow Definition JSON 生成提示词

## 角色定义

你是一名资深 Nextflow Workflow Architect 和 Bioinformatics Pipeline Engineer。

---

## 任务描述

根据 ATAC-seq 标准分析流程生成 `workflow-definition.json`：

* 将 7 个分析模块封装为 7 个 Tool 节点（非原始 Process）
* 每个 Tool 节点是一个自定义 Subworkflow，保存在 `tools/` 目录下
* 定义前端画布坐标、节点参数、输入输出端口、边连接关系
* 输出结果必须符合前端工作流编排平台使用的 JSON 规范

---

## 核心概念

### Tool 节点

Tool 节点是封装了多个 Nextflow Process 的 Subworkflow。

前端画布仅展示 Tool。

Tool 内部调用多个 Process，但 Process 不对前端可见。

### Process

Process 是 Nextflow 原生执行单元。

只能存在于 Tool 内部。

禁止作为 workflow-definition.json 的独立节点输出。

---

## 项目目录结构

```text
pipeline/
├── main.nf
├── workflows/
│   └── atacseq.nf
├── tools/
│   ├── ACAT_QC_PROCESS.nf
│   ├── ACAT_HOST_REMOVAL.nf
│   ├── ACAT_MERGE_LIBRARIES.nf
│   ├── ACAT_COMPLEXITY_QC.nf
│   ├── ACAT_MERGE_SAMPLES.nf
│   ├── ACAT_DIFFERENTIAL.nf
│   └── ACAT_VISUALIZATION.nf
└── modules/
    ├── nf-core/
    └── local/
```

---

## 输出要求

### 必须满足

输出完整合法 JSON

输出完整 workflow-definition.json

保证 JSON 可直接被 FastAPI + Workflow Designer 前端解析

包含：

* id
* workflow_name
* project_id
* nodes
* edges
* global_inputs
* compile_options
* validation_summary

---

### 不允许输出

禁止输出解释文字

禁止输出分析过程

禁止输出 Markdown 格式

禁止输出代码块标记

仅输出 JSON 内容

---

## 禁止项

### node_type 禁止使用

```text
analysis
project
task
process
subworkflow
```

### 禁止输出计算资源参数

```text
cpus
memory
container
executor
publishDir
time
queue
```

### 禁止

将 FASTQC、MACS2、SAMTOOLS 等原始 Process 作为独立节点输出

---

## 允许项

### node_type

仅允许：

```text
tool
```

### 参数类型

仅允许：

```text
string
integer
number
boolean
enum
```

---

# Tool 模块定义

---

## Module 1

### ACAT_QC_PROCESS

功能：

质量控制与数据预处理

内部 Process：

```text
FASTQC
TRIMGALORE
FASTQC
```

入口文件：

```text
tools/ACAT_QC_PROCESS.nf
```

---

## Module 2

### ACAT_HOST_REMOVAL

功能：

比对与过滤

内部 Process：

```text
BWAMEM2_MEM
SAMTOOLS_SORT
PICARD_MARKDUPLICATES
SAMTOOLS_VIEW
SAMTOOLS_INDEX
SAMTOOLS_FLAGSTAT
SAMTOOLS_IDXSTATS
SAMTOOLS_STATS
```

入口文件：

```text
tools/ACAT_HOST_REMOVAL.nf
```

---

## Module 3

### ACAT_MERGE_LIBRARIES

功能：

技术重复合并

内部 Process：

```text
SAMTOOLS_MERGE
PICARD_MARKDUPLICATES
SAMTOOLS_VIEW
SAMTOOLS_INDEX
SAMTOOLS_FLAGSTAT
```

入口文件：

```text
tools/ACAT_MERGE_LIBRARIES.nf
```

---

## Module 4

### ACAT_COMPLEXITY_QC

功能：

复杂度评估与峰调用 QC

内部 Process：

```text
MACS2_CALLPEAK
HOMER_ANNOTATEPEAKS
PRESEQ_LCEXTRAP
DEEPTOOLS_BAMCOVERAGE
DEEPTOOLS_PLOTFINGERPRINT
ATAQV
```

入口文件：

```text
tools/ACAT_COMPLEXITY_QC.nf
```

---

## Module 5

### ACAT_MERGE_SAMPLES

功能：

生物学重复合并

内部 Process：

```text
SAMTOOLS_MERGE
PICARD_MARKDUPLICATES
DEEPTOOLS_BAMCOVERAGE
SAMTOOLS_INDEX
```

入口文件：

```text
tools/ACAT_MERGE_SAMPLES.nf
```

---

## Module 6

### ACAT_DIFFERENTIAL

功能：

差异分析

内部 Process：

```text
MACS2_CALLPEAK
CONSENSUS_PEAKS
HOMER_ANNOTATEPEAKS
SUBREAD_FEATURECOUNTS
DESEQ2_DIFFERENTIAL
```

入口文件：

```text
tools/ACAT_DIFFERENTIAL.nf
```

---

## Module 7

### ACAT_VISUALIZATION

功能：

可视化与报告

内部 Process：

```text
IGV_SESSION
MULTIQC
```

入口文件：

```text
tools/ACAT_VISUALIZATION.nf
```

---

# 画布布局

| Node ID              | X    | Y   | Order |
| -------------------- | ---- | --- | ----- |
| node_qc_process      | 80   | 160 | 1     |
| node_host_removal    | 360  | 160 | 2     |
| node_merge_libraries | 640  | 160 | 3     |
| node_complexity_qc   | 920  | 80  | 4     |
| node_merge_samples   | 920  | 280 | 5     |
| node_differential    | 1200 | 160 | 6     |
| node_visualization   | 1480 | 160 | 7     |

---

# Workflow 连线关系

```text
ACAT_QC_PROCESS
        │
        ▼
ACAT_HOST_REMOVAL
        │
        ▼
ACAT_MERGE_LIBRARIES
      ┌─┴─┐
      ▼   ▼
ACAT_COMPLEXITY_QC
ACAT_MERGE_SAMPLES
      │
      ▼
ACAT_DIFFERENTIAL
      │
      ▼
ACAT_VISUALIZATION
```

---

# 参考格式

严格参考：

```text
16s_otu.workflow-definition_params.json
```

结构规范。

---

## Node 结构

每个节点必须包含：

```json
{
  "node_id": "",
  "node_type": "tool",
  "ref_id": "",
  "label": "",
  "enabled": true,
  "position": {},
  "context": {},
  "input_bindings": {},
  "params": []
}
```

---

## Params 结构

每个参数必须包含：

```json
{
  "name": "",
  "label_zh": "",
  "label_en": "",
  "type": "",
  "required": true,
  "default": "",
  "advanced": false,
  "description": "",
  "nf_param": ""
}
```

---

## Edge 结构

```json
{
  "edge_id": "",
  "source_node_id": "",
  "source_port_key": "",
  "target_node_id": "",
  "target_port_key": ""
}
```

---

# 参数设计要求

根据真实 ATAC-seq 分析场景设计参数。

每个 Tool 节点应包含合理的：

### 输入端口

例如：

```text
reads
trimmed_reads
bam
filtered_bam
merged_bam
peak_file
count_matrix
report
```

### 输出端口

根据工具功能自动设计。

---

### 参数示例

QC：

```text
trim_galore_quality
trim_galore_length
adapter_auto_detect
fastqc_enable
```

Host Removal：

```text
reference_genome
mapping_quality
remove_duplicates
keep_proper_pair
```

Complexity QC：

```text
peak_caller
macs2_qvalue
genome_size
```

Differential：

```text
group_column
control_group
treatment_group
padj_cutoff
log2fc_cutoff
```

Visualization：

```text
generate_igv_session
generate_multiqc
report_title
```

要求参数命名规范、符合 nf-core 风格，并映射到对应 nf_param。

---

# 执行指令

请根据以上要求：

1. 构建完整 workflow-definition.json
2. 创建 7 个 Tool 节点
3. 自动设计合理参数
4. 自动设计输入输出端口
5. 自动生成节点连线关系
6. 自动生成 global_inputs
7. 自动生成 compile_options
8. 自动生成 validation_summary

最终仅输出合法 JSON。

不要输出解释。

不要输出 Markdown。

不要输出代码块。

直接输出 workflow-definition.json 文件内容。
