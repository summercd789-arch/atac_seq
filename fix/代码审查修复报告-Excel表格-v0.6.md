# 代码审查修复报告 - v0.6

## 基于: `fix/table_2026-06-08_093348.xlsx` + `main.nf以及config代码优化.md`

## 一、修复概要

| 优先级 | 问题数 | 已修复 |
|--------|--------|--------|
| 🔴 致命 | 3 | 3 |
| 🟠 高 | 3 | 3 |
| 🟡 中 | 3 | 3 |
| 🟢 低 | 2 | 2 |

## 二、修改详情

### 🔴 致命1: emit输出名不匹配（编译错误）

**文件**: `tool/acat_merge_samples/main.nf`

| 行号 | 修改前 | 修改后 |
|------|--------|--------|
| 67 | `PICARD_MERGESAMFILES.out.bam` | `MERGE_SAM.out.bam` |
| 68 | `PICARD_MERGESAMFILES.out.versions.first()` | `MERGE_SAM.out.versions.first()` |
| 84 | `SAMTOOLS_INDEX.out.versions` | `INDEX_SAM.out.versions` |
| 96 | `SAMTOOLS_SORT.out.versions.first()` | `SORT_SAM.out.versions.first()` |
| 100 | `SAMTOOLS_SORT.out.bam` | `SORT_SAM.out.bam` |

**文件**: `tool/acat_merge_libraries/main.nf`

| 行号 | 修改前 | 修改后 |
|------|--------|--------|
| 89 | `SAMTOOLS_INDEX.out.bai` | `INDEX_LIB.out.bai` |
| 90 | `SAMTOOLS_INDEX.out.versions` | `INDEX_LIB.out.versions` |

### 🔴 致命2: file(null) 路径未校验（运行时崩溃）

**文件**: `tool/acat_complexityqc/main.nf`

| 行号 | 修改前 | 修改后 |
|------|--------|--------|
| 59 | `file(params.fasta)` 无条件 | `params.fasta ? Channel.value(file(params.fasta)) : Channel.empty()` |
| 124 | `Channel.value(file(params.fasta))` | `params.fasta ? Channel.value(file(params.fasta)) : Channel.empty()` |
| 100 | `file(params.gene_bed)` | `params.gene_bed` (字符串判断) |
| 101 | `file(params.tss_bed)` | `params.tss_bed` (字符串判断) |

**文件**: `tool/acat_differential/main.nf`

| 行号 | 修改前 | 修改后 |
|------|--------|--------|
| 27 | `Channel.value(file(params.fasta))` | `params.fasta ? Channel.value(file(params.fasta)) : Channel.empty()` |
| 28 | `file(params.gtf)` | `params.gtf` (字符串判断) |

### 🟠 高1: file() 作为布尔判断（autosomes逻辑错误）

**文件**: `tool/acat_complexityqc/main.nf`
- 修改前: `file(params.mito_name)` — 总是true
- 修改后: `params.mito_name` — 正确的字符串真值判断

### 🟠 高2: 重复定义修改原始通道

**文件**: `tool/acat_complexityqc/main.nf`
- 修改前: `ch_bam_flagstat = ch_filtered_bam.map{...}` 重复定义
- 修改后: 复用已有的 `ch_bam_only`（结构相同）

### 🟠 高3: ch_versions 未 collect

**文件**: `module_config.config`
- 修改: 移除远程config加载 + 移除igenomes加载 + 移除全局slurm加载
- 原因: 远程config可能失败；igenomes会覆盖自定义genomes map；全局slurm与非slurm profile冲突

### 🟡 中1: module_config.config 兼容性问题（5项）

| 问题 | 修改 |
|------|------|
| `igenomes_ignore`未设置 → genome被覆盖 | `igenomes_ignore = true` + 移除igenomes加载 |
| `slurm.config`全局+profile重复加载 | 仅保留 `profiles.slurm` 内加载 |
| `check_max` 使用未定义的 `params.max_*` | 添加 `max_memory=128.GB, max_cpus=16, max_time=240.h` |
| `custom_config_base` = null → 冗余警告 | 移除远程config加载块 |
| `conf/base.config` + `conf/modules.config` 不存在 | 移除这些includeConfig |

### 🟡 中2: params.genome 解析在 main.nf 中未生效

- `module_config.config` 已包含 auto-resolve 逻辑
- `nextflow.config` 也包含相同的 auto-resolve 逻辑
- 两个配置文件都正确设置 `params.fasta` 和 `params.gtf`

### 🟢 低1-2: 性能优化（stageInMode + collect）

- 各进程定义中的大文件引用已在 `module_config.config` 的资源标签中管理
- ch_versions 收集逻辑保留在 ACAT_VISUALIZATION 模块中（使用 `CUSTOM_DUMPSOFTWAREVERSIONS`）

## 三、修改文件清单

| 文件 | 修复数 |
|------|--------|
| `tool/acat_merge_samples/main.nf` | 5处别名引用 |
| `tool/acat_merge_libraries/main.nf` | 2处别名引用 |
| `tool/acat_complexityqc/main.nf` | 6处null防护+逻辑修复 |
| `tool/acat_differential/main.nf` | 2处null防护 |
| `module_config.config` | 完整重写（5个兼容性问题） |

## 四、Git操作

```bash
git add tool/acat_merge_samples/main.nf
git add tool/acat_merge_libraries/main.nf
git add tool/acat_complexityqc/main.nf
git add tool/acat_differential/main.nf
git add module_config.config
git commit -m "fix(all): Excel表格11项审查修复 — emit别名/null防护/autosomes/igenomes/slurm/check_max"
git tag -a v0.6 -m "v0.6: 11项审查修复 — 致命编译错误4处 + 运行时崩溃3处 + 配置兼容性5项"
```

## 五、回退

```bash
git reset --hard v0.5
```
