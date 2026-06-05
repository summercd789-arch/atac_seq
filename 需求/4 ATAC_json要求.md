# 你是一名资深 Nextflow Workflow Architect 和 Bioinformatics Pipeline Engineer。

# 任务：

1. 根据 ATAC-seq 标准分析流程生成 workflow-definition.json。

2. 输出格式必须严格参考 16s_otu.workflow-definition_params.json。

# 要求：

1. 输出完整合法 JSON。

2. 不允许输出解释文字。

3. 工作流必须由 Tool Node 组成。

禁止生成：

analysis
project
task
process

仅允许：

tool

4. 每个节点必须包含：

node_id
node_type
ref_id
label
enabled
position
context
params

5. context必须包含：

stage
order
entry_file

6. entry_file必须映射真实Nextflow Module路径，例如：

modules/nf-core/fastqc/main.nf
modules/nf-core/fastp/main.nf
modules/nf-core/bowtie2/align/main.nf
modules/nf-core/samtools/sort/main.nf
modules/nf-core/picard/markduplicates/main.nf
modules/nf-core/macs2/callpeak/main.nf
modules/nf-core/deeptools/bamcoverage/main.nf
modules/nf-core/multiqc/main.nf

7. 自动构建完整DAG。

标准ATAC工具链：

FASTQC
FASTP
BOWTIE2_ALIGN
SAMTOOLS_SORT
PICARD_MARKDUP
SAMTOOLS_FILTER
MACS2_CALLPEAK
CHIPSEEKER_ANNOTATION
DEEPTOOLS_BAMCOVERAGE
MULTIQC
SUMMARY_REPORT

8. 自动生成edges。

9. 自动生成global_inputs。

至少包含：

input
metadata

10. 自动提取所有常用参数。

包括但不限于：

FastP
Bowtie2
SAMtools
Picard
MACS2
DeepTools
MultiQC

11. 参数必须输出：

name
label_zh
label_en
type
required
default
advanced
description
nf_param

12. type仅允许：

string
integer
number
boolean
enum

13. 为每个参数提供合理默认值。

14. 标记高级参数：

advanced=true

普通参数：

advanced=false

15. 输出所有用户可调参数。

16. 不输出计算资源参数：

cpus
memory
container
executor
publishDir

17. 所有参数必须映射到对应nf_param。

18. 所有节点必须包含input_bindings和params字段，即使为空数组。

19. 所有节点必须包含enabled=true。

20. 输出结果必须是完整workflow-definition.json，不允许返回Markdown，不允许解释。
21. 为ATACseq流程的7个模块生成统一的前端JSON接口规范，用于Web界面参数配置和结果展示。

---

## JSON接口规范要求

### 1. workflow-definition.json 整体结构

```json
{
  "workflow_id": "atacseq",
  "workflow_name": "ATAC-seq Analysis Pipeline",
