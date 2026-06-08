# nextflow.config genome 动态选择修改报告 - v0.5

## 一、修改概要

- 涉及维度：基因组管理、参数配置
- 涉及文件：
  - `nextflow.config`
  - `tool/acat_qc_process/main.nf`
  - `tool/acat_host_removal/main.nf`
  - `tool/acat_merge_libraries/main.nf`
  - `tool/acat_complexityqc/main.nf`
  - `tool/acat_merge_samples/main.nf`
  - `tool/acat_differential/main.nf`
  - `tool/acat_visualization/main.nf`

## 二、nextflow.config 修改

### 2.1 genomes map 移出 params {} 块

修改前: `genomes = [...]` 位于 `params {}` 内部
修改后: `genomes = [...]` 位于 `params {}` 之外，与 `params` 同级

### 2.2 基因组路径完整化

| 基因组 | fasta | gtf |
|--------|-------|-----|
| `hg19` | `/data-nfs/.../hg19/.../genome.chr.fa` | `/data-nfs/.../hg19/.../genes.chr.gtf` |
| `GRCh38` | `/data-nfs/.../refdata-gex-GRCh38-2024-A/fasta/genome.fa` | `/data-nfs/.../refdata-gex-GRCh38-2024-A/genes/genes.gtf` |
| `mm10` | `/data-nfs/.../refdata-gex-GRCm39-2024-A/fasta/genome.fa` | `/data-nfs/.../refdata-gex-GRCm39-2024-A/genes/genes.gtf` |

### 2.3 auto-resolve 引用修正

修改前: `params.genomes[params.genome]`
修改后: `genomes[params.genome]`（genomes已移出params，直接引用顶层变量）

### 2.4 索引参数全部设为 null

`bwa_index`, `bowtie2_index`, `chromap_index`, `star_index` 全部 = `null`，由流程内部构建。

## 三、7个模块 main.nf 修改

每个模块文件头部添加注释标注：

```groovy
// Reference files: params.fasta[, params.gtf] resolved via --genome <key> from nextflow.config
```

| 模块 | 依赖的参考文件 |
|------|---------------|
| acat_qc_process | 无（仅使用 reads） |
| acat_host_removal | `params.fasta`（比对用） |
| acat_merge_libraries | `params.fasta`（Picard用） |
| acat_complexityqc | `params.fasta`, `params.gtf`（MACS2/HOMER/feCounts） |
| acat_merge_samples | `params.fasta`（Picard用） |
| acat_differential | `params.fasta`, `params.gtf`（MACS2/HOMER/feCounts/DESeq2） |
| acat_visualization | `params.fasta`（IGV用） |

## 四、Git 操作命令

```bash
git add nextflow.config
git add tool/acat_qc_process/main.nf
git add tool/acat_host_removal/main.nf
git add tool/acat_merge_libraries/main.nf
git add tool/acat_complexityqc/main.nf
git add tool/acat_merge_samples/main.nf
git add tool/acat_differential/main.nf
git add tool/acat_visualization/main.nf
git commit -m "feat(config): genomes移出params块 + GRCh38/mm10路径 + 7模块--genome注释"
git tag -a v0.5 -m "v0.5: --genome动态基因组选择 + 模块注释统一"
```

## 五、回退方案

```bash
git reset --hard v0.4
```

## 六、验证

```bash
nextflow run main.nf -profile test --genome hg19
```
