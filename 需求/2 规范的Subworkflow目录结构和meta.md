# 任务：生成规范的Subworkflow目录结构和meta.yml配置

## 目录结构规范
subworkflows/
└── local/
├── acat_qc_process/
│   ├── main.nf
│   └── meta.yml
│
├── acat_host_removal/
│   ├── main.nf
│   └── meta.yml
│
├── acat_merge_libraries/
│   ├── main.nf
│   └── meta.yml
│
├── acat_complexityqc/
│   ├── main.nf
│   └── meta.yml
│
├── acat_merge_samples/
│   ├── main.nf
│   └── meta.yml
│
├── acat_differential/
│   ├── main.nf
│   └── meta.yml
│
├── acat_visualization/
│   ├── main.nf
│   └── meta.yml

## meta.yml 标准模板

```yaml
name: "[模块名称小写]"

description: |
  [从CSV purpose列提取的功能描述]

keywords:
  - atac-seq
  - [从CSV Tool列提取]

modules:
  - [引用的process模块列表]

input:
  - name: [输入通道名]
    description: |
      [输入描述，包含格式说明]
      格式: [ val(meta), [ path(file) ] ]
    type: channel
    required: true/false
    pattern: "[文件匹配模式]"

output:
  - name: [输出通道名]
    description: |
      [输出描述]
      格式: [ val(meta), path(file) ]
    type: channel
    pattern: "[从CSV Output Files列提取]"

params:
  - name: "[CSV Name列]"
    label_zh: "[CSV Description列]"
    label_en: "[CSV Label列]"
    type: "[CSV Type列转换: Integer->integer, Boolean->boolean, String->string, Float->number]"
    required: false
    default: "[CSV Default列]"
    advanced: "[CSV Advanced列: 0->false, 1->true]"
    description: "[CSV Description列]"
    nf_param: "params.[工具前缀]_[CSV Name列]"
    cli_flag: "[从CSV CLI Example提取]"

script: |
  执行步骤：
  [从CSV Stage列提取的步骤列表]

dependencies:
  upstream: [上游模块]
  downstream: [下游模块]


