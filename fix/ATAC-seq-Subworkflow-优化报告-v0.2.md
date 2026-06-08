# ATAC-seq Subworkflow 优化报告 - v0.2

## 一、本次修改概要

- 涉及维度：1(功能完整性)、2(I/O正确性)、5(as别名)、6(缓存复用)、7(扇入扇出)
- 涉及模块：全部7个模块
- 修改文件清单：
  - `tool/acat_qc_process/main.nf`
  - `tool/acat_host_removal/main.nf`
  - `tool/acat_merge_libraries/main.nf`
  - `tool/acat_complexityqc/main.nf`
  - `tool/acat_merge_samples/main.nf`
  - `tool/acat_differential/main.nf`
  - `tool/acat_visualization/main.nf`

## 二、问题定位与修改详情

### 文件：tool/acat_qc_process/main.nf

- **问题1 (维5 as别名)**：FASTQC只导入一次，但文档3要求对raw reads和trimmed reads各调用一次FASTQC。缺少`as`别名区分。
- **问题2 (维1 功能缺失)**：缺少trimming后的FASTQC调用。
- **修改**：`include { FASTQC }` → `include { FASTQC as FASTQC_RAW }` + `include { FASTQC as FASTQC_TRIMMED }` + 增加trimming后FASTQC调用

### 文件：tool/acat_host_removal/main.nf

- **问题1 (维5 as别名)**：`FASTQ_ALIGN_BOWTIE2/BWA/CHROMAP`和`BAM_MARKDUPLICATES_PICARD`缺少`as`别名
- **问题2 (维2 emit匹配)**：emit名`bam_sorted`不符合workflow-definition.json的`filtered_bam`端口名，下游Module 3使用`filtered_bam`接收
- **修改**：添加as别名 + emit名改为`filtered_bam`

### 文件：tool/acat_merge_libraries/main.nf

- **问题1 (维5 as别名)**：`PICARD_MERGESAMFILES`、`PICARD_MARKDUPLICATES`、`SAMTOOLS_INDEX`、`SAMTOOLS_SORT`缺少`as`别名
- **修改**：全部添加唯一`as`别名

### 文件：tool/acat_complexityqc/main.nf

- **问题1 (维6 缓存复用)**：MultiQC header文件使用`file()`直接读取，但未包装`Channel.value()`——作为队列通道可能被耗尽
- **修改**：所有`file("${projectDir}/assets/...")` 包装为 `Channel.value(file(...))`

### 文件：tool/acat_merge_samples/main.nf

- **问题1 (维5 as别名)**：`PICARD_MERGESAMFILES`、`PICARD_MARKDUPLICATES`、`SAMTOOLS_INDEX`、`SAMTOOLS_SORT`缺少`as`别名
- **修改**：全部添加唯一`as`别名

### 文件：tool/acat_differential/main.nf

- **问题1 (维6 缓存复用)**：`file("${projectDir}/assets/...")`未包装`Channel.value()`
- **修改**：全部包装为`Channel.value(file(...))`

### 文件：tool/acat_visualization/main.nf

- **问题1 (维6 严重)**：`ch_flagstat_reports.collect{it[1]}`、`ch_peak_files.collect{it[1]}`、`ch_complexity_metrics.collect{it[1]}`、`ch_fastqc_reports.collect{it[1]}`等在MultiQC调用中被重复消费——队列通道每次`.collect{}`都会耗尽，导致后续位置收到空通道
- **问题2 (维7 扇入)**：应先将所有QC通道转为值通道(`.collect()`一次)，再传递给MultiQC的多个输入端口
- **修改**：预先collect所有QC通道为值通道，然后通过闭包或直接传递给MultiQC各端口

## 三、Git操作命令

```bash
git add tool/acat_qc_process/main.nf tool/acat_host_removal/main.nf tool/acat_merge_libraries/main.nf tool/acat_complexityqc/main.nf tool/acat_merge_samples/main.nf tool/acat_differential/main.nf tool/acat_visualization/main.nf
git commit -m "fix(all): as别名补全、emit匹配修复、channel缓存复用防耗尽、扇入优化"
git tag -a v0.2 -m "v0.2: 8维度审查修复——as别名、channel缓存、emit对齐、扇入优化"
```

## 四、回退方案

```bash
git reset --hard v0.1
```

## 五、本次修改对JSON的影响

- 是否需要改JSON：**否**
- JSON中input_bindings端口名与修复后的emit名一致，无需修改workflow-definition.json
- ## main.nf 审查与修改
## main.nf 审查与修改 —— 子模块串联专项检查

### 核心目标

`main.nf` 作为顶层组装层，职责是**按正确顺序串联各 subworkflow，并保证上游 `emit` 与下游 `take` 接口精确匹配**。本维度专查「接口对接」与「组装逻辑」。

### 检查项清单

| 编号 | 检查项 | 说明 |
|------|--------|------|
| 1 | take 定义匹配 | 调用子模块时传入的参数，**数量、顺序、含义**是否与该子模块 `take` 块完全一致 |
| 2 | 数据类型匹配 | 传入通道是 **队列通道 / 值通道** 是否符合 take 预期；元组结构（如 `[meta, reads]`）层级是否一致 |
| 3 | emit 承接 | 上游子模块 `emit` 的每个输出，下游是否用正确的 `.out.xxx` 名称承接，**命名拼写一致** |
| 4 | 组装顺序 | 子模块调用顺序是否符合数据依赖（QC → 比对 → 去宿主 → 合并 → 分析 → 可视化）无前后颠倒 |
| 5 | meta 一致性 | 各模块间传递的 `meta` map 字段是否连贯，分组 / 合并所需的 key（如 `id`、`sample`、`group`）是否始终存在 |
| 6 | 通道复用安全 | 同一上游 `emit` 被多个下游消费时，是否为值通道或经 `.collect()`/`.first()`，避免队列通道耗尽 |
| 7 | 可选输入处理 | take 中可选参数（如 blacklist、对照样本）未提供时，是否给出空通道 `Channel.empty()` 或默认值，而非报错 |
| 8 | 中间产物传递 | 跨模块需要的中间文件（索引、统计表）是否正确从上游 emit 透传到下游 take，无中途丢失 |
| 9 | 命名作用域 | 子模块调用别名（`include { X as Y }`）是否与实际调用名一致，无重复 include 冲突 |
| 10 | 输出汇总 | 最终需要进入 MultiQC / 报告的产物，是否在顶层用通道 `.mix()`/`.collect()` 正确汇总 |
| 11 | 空通道传播 | 上游某分支无数据时（`Channel.empty()`），下游是否能正常跳过而不阻塞整个流程 |
| 12 | 单一职责 | `main.nf` 只做组装，**不应包含具体 Process 逻辑或数据处理操作**，处理逻辑应下沉到子模块 |

### 接口对接核对表（输出时必填）

针对**每一对相邻子模块连接**，逐行核对：

| 上游模块.emit | 数据结构 / 类型 | 下游模块.take | 是否匹配 | 问题说明 |
|---------------|----------------|---------------|---------|---------|
| `ACAT_QC.out.reads` | `[meta, [fq1,fq2]]` 队列 | `ACAT_HOST_REMOVAL` take[0] | ✅ / ❌ | … |
| `ACAT_HOST_REMOVAL.out.bam` | `[meta, bam]` 队列 | `ACAT_MERGE_LIBRARIES` take[0] | ✅ / ❌ | … |
| … | … | … | … | … |

> 任意一行为 ❌（接口不匹配 / 类型错误 / 命名不一致），必须给出 修改前 → 修改后 片段并修复。

### 输出要求

1. 先列出 `main.nf` 中**所有子模块调用**及其传参
2. 填写上方「接口对接核对表」，逐对连接核对
3. 对每处不匹配，标注完整路径 `D:\dev\bio_project\atac_seq\nf-core-acatseq\main.nf`，给出 修改前 → 修改后 代码片段
4. 修改严格遵守：**在原文件基础上增量修改，保留原有 include / workflow / take / emit 结构，不重写整体**

---
### 审查前置（强制执行）

在开始任何审查前，**必须先完整读取**以下两个文件，并逐条核对，不得跳过、不得凭记忆推断：

| 文件 | 完整路径 | 用途 |
|------|----------|------|
| 审查标准文件 | `D:\dev\bio_project\atac_seq\nf-core-acatseq\需求\5 ATAC-seq Subworkflow 代码审查与优化提示词.md` | **所有审查维度的唯一依据**，须逐维度核对 |
| 待审查文件 | `D:\dev\bio_project\atac_seq\nf-core-acatseq\main.nf` | 本次审查与修改的目标文件 |

### 维度完整性自检（防止遗漏）

审查标准文件中包含**多个维度（维度 1 ~ 维度 N）**。执行时必须：

1. **先列出**标准文件中定义的**全部维度清单**（编号 + 名称）
2. **逐一**对照每个维度审查 `main.nf`，**不得跳过任何一个**
3. 审查结束后，**输出维度覆盖核对表**，确认每个维度都已检查

> ⚠️ 已知历史遗漏：**main.nf 审查与修改** 与 **维度 8（最终模块化达标检查）** 曾被漏检，本次必须明确覆盖这两个维度。

### 维度覆盖核对表（输出时必填）

| 维度编号 | 维度名称 | 是否已检查 | 发现问题数 |
|--|----------|-----------|-----------|
| 维度 1 | … | ✅ / ❌ | n |
| … | … | … | … |
| … |  main.nf 审查与修改 | ✅ | n |
| … | … | … | … |
| 维度 8 | 最终模块化达标检查 | ✅ | n |

> 表中任意一行为 ❌，视为审查未完成，必须补齐后再输出结论。

### 修改方式约束（强制）

| 约束项 | 说明 |
|--------|------|
| 保留原有框架 | 保留原有 include / workflow / take / emit 结构，仅修正问题处 |
| 修改前后对比 | 关键修改给出 修改前 → 修改后 片段 |

---
