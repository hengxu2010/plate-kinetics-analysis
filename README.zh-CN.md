# 孔板动力学分析（Plate Kinetics Analysis）

[English](README.md) · **中文**

**版本 3.24.3** · hx_mao · MIT 许可

分析 96 孔和 384 孔板的动力学曲线：导入仪器文件和表格，给孔分组（需要时可以分好几层），计算起峰时间、T50 等曲线参数，
用统计检验比较各组，导出图片、表格和报告。整个程序就是一个 HTML 文件，在浏览器里运行，也能离线使用，还有 Windows 桌面版。

## 链接

| 是什么 | 网址 |
| --- | --- |
| 在浏览器里直接用（不用安装） | https://kinetics.synsaa.com/ |
| 下载最新版（Windows 桌面版、便携版、离线用的单个 HTML 文件） | https://github.com/hengxu2010/plate-kinetics-analysis/releases/latest |
| 所有版本和每版改了什么 | https://github.com/hengxu2010/plate-kinetics-analysis/releases |
| 报告问题、提问 | https://github.com/hengxu2010/plate-kinetics-analysis/issues |
| 引用本软件（DOI） | https://doi.org/10.13140/RG.2.2.10226.06081 |
| 项目总页面 | https://synsaa.com/ |
| Plate Kinetics Live：实时记录 BMG 读板仪实验的程序 | https://github.com/hengxu2010/plate-kinetics-live |

## 下载

| 文件（[发布版 v3.24.3](https://github.com/hengxu2010/plate-kinetics-analysis/releases/tag/v3.24.3)） | 是什么 |
| --- | --- |
| `PlateKineticsAnalysis_v3.24.3.html` | 整个程序，一个 HTML 文件：用较新的电脑浏览器打开即可，也能离线用。本仓库里的 `PlateKineticsAnalysis.html` 就是它。 |
| `PlateKineticsAnalysis-Setup.exe` | Windows 桌面版（安装包）。能打开 `.pkd` 文件（项目，以及 Plate Kinetics Live 的实验文件）和以前的项目文件（`.json`、`.pkproj`）；会到本仓库检查更新，只安装和 `SHA256SUMS.txt` 校验一致的版本。 |
| `PlateKineticsAnalysis-portable.zip` | 同一个桌面版，免安装 |
| `SHA256SUMS.txt` | 以上文件的 SHA-256 校验码 |

[在线版](https://kinetics.synsaa.com/) 2026-12-04 起运行的就是这个版本；网站由作者单独维护，以后可能更新到更新的版本。

## 界面截图

只用了模拟数据：程序自带的示例数据（“先看示例数据”及示例分组）和一块模拟的 384 孔板。

### 1. 总览

[![总览：每孔曲线缩略图、分组均值曲线和分组统计](docs/screenshots/zh/01-overview.png)](docs/screenshots/zh/01-overview.png)

每个孔里的曲线缩略图、带 ± SD 误差带的分组均值曲线，以及分组统计（起峰时间、T50、最大荧光……）。

### 2. 导入

[![导入：自动识别文件的排法并给出预览](docs/screenshots/zh/02-import.png)](docs/screenshots/zh/02-import.png)

自动识别表格文件：排法、孔数、时间点和读数间隔、样品名，导入前可以在预览里核对。

### 3. 热图和曲线参数

[![起峰时间热图、选中孔的曲线和参数](docs/screenshots/zh/03-heatmap-parameters.png)](docs/screenshots/zh/03-heatmap-parameters.png)

孔板的起峰时间热图；选中孔的曲线带参数标记（起峰时间、T50、平台、最大斜率切线），下面是这些孔的每孔参数。

### 4. 分组层和交叉表

[![384 孔板按样品和稀释度两层分组，以及交叉表](docs/screenshots/zh/04-layers-cross-table.png)](docs/screenshots/zh/04-layers-cross-table.png)

一块 384 孔板分成两个分组层（样品、稀释度），在孔板上叠加显示；按稀释度的分组均值曲线；样品 × 稀释度的起峰时间交叉表（阳性孔 / 有效孔，均值 ± SD）。

### 5. 组间比较

[![组间比较：每个孔、均值 ± SD、各组对阳性对照的检验](docs/screenshots/zh/05-group-comparison.png)](docs/screenshots/zh/05-group-comparison.png)

每组的每个孔、均值 ± SD，标出没有起峰的孔；各组与阳性对照比较（Welch t 检验，Holm 校正），以及总体检验。

## 功能

- **导入**：Excel 工作簿（XLSX、XLSM、XLSB、XLS、ODS）、CSV 和文本表格，或直接粘贴表格；QPS、QPSX、Bio-Rad PCRD、BMG RUC 仪器原始文件；Plate Kinetics Live 的 `.pkd` 实验文件。自动识别常见排法、孔位、通道和时间；可一次导入多个文件，每个通道分开。
- **孔板和分组**：96 或 384 孔；样品命名、复孔分组、颜色、排除孔；最多 6 个分组层（例如样品、稀释度、复孔），可单层、叠加或分板对照显示；框线和可复用的孔板布局。
- **曲线参数**：基线、最大信号、起峰时间、T50、达到平台时间、最大斜率、曲线下面积、Fmax/F0，定义和时间窗都可设置；阈值线和截止线可以在图上直接拖动；分析设置可所有数据集统一，也可每个数据集单独设。
- **统计**：分组统计（均值 ± SD、SEM、CV% 或中位数）、两个分组层的交叉表，以及参数对比图：Welch t 检验、Mann–Whitney U 检验或 Fisher 精确检验，对照组比较或两两比较，Holm 或 Bonferroni 校正。
- **导出和项目**：SVG/PNG 图片、孔板布局、Excel 工作簿、CSV 表格、HTML 和 PDF 报告；项目可保存成文件再打开；同一块板的两个数据集可以拼接成一个。
- 中文和英文界面；浅色和深色主题。

## 快速上手

1. 打开 [在线版](https://kinetics.synsaa.com/)，或从 [发布版](https://github.com/hengxu2010/plate-kinetics-analysis/releases/tag/v3.24.3) 下载 `PlateKineticsAnalysis_v3.24.3.html`，用较新的电脑浏览器打开（Windows 上也可以装桌面版）。
2. 点 **导入数据**，选择仪器导出的文件或表格。
3. 在预览里核对识别出的数据块、通道、孔位和时间单位。文件里只有循环数、没有采样时间时，填上真实的读数间隔。
4. 给孔命名、分组，检查排除的孔，选好分析设置。
5. 看曲线和结果，导出图片、表格或报告。保存项目，以后接着做。

识别范围是已经实现的文件排法：换了新仪器或新的导出格式时，请在导入预览里核对。

## 本机分析和共享房间

导入和分析都在浏览器里完成，不上传任何数据。创建或编辑共享房间时，所选项目的数据会发送到协作服务器。共享房间需要 `/api/collab/` 下配套的服务器，不在本发布版里；从文件打开或作为静态网页托管时，提供的是单机分析。

## 引用

hx_mao (2026). *Plate Kinetics Analysis* (Version 3.24.3) [Computer software]. https://doi.org/10.13140/RG.2.2.10226.06081

DOI 是在 3.5.1 版时登记的：[ResearchGate 软件记录](https://www.researchgate.net/publication/417781156_Plate_Kinetics_Analysis_v351_A_Browser-Based_Tool_for_96-_and_384-Well_Kinetic_Data) · [固定的 v3.5.1 发布版](https://github.com/hengxu2010/plate-kinetics-analysis/releases/tag/v3.5.1)。
机器可读的引用信息见 [`CITATION.cff`](CITATION.cff)。

## 许可

程序本身的代码采用 [MIT 许可](LICENSE)，版权归 hx_mao。内置的 SheetJS 社区版 0.20.3 保留其 Apache License 2.0 条款和声明（在 `PlateKineticsAnalysis.html` 里）；Windows 桌面版还带有微软 Edge WebView2 SDK 的文件，适用其自己的许可。详见 [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt)。

反馈问题时，请写明程序版本、浏览器和复现步骤；如果附示例数据，请先去掉不宜公开的信息。

<details>
<summary>3.5.1 以后的版本变化</summary>

3.6 分析设置改为从顶栏展开的一条；3.7 快速分组、点左上角版本号可把程序存成一个 HTML 文件离线使用；3.8 可拖动的阈值线和截止线、参数标注可选、实验备注；3.9.0 分析设置“所有实验统一 / 每个实验单独”；3.9.1 修正导入识别、统计说明、导出图中的阈值线和截止线、自动保存等约二十处问题；3.10 读文件更可靠、孔板框线、一次选几个组、点行号列号选孔、曲线图可选宽或正方、导出注明来源；3.11 拼接：把同一块板的两个数据集按孔位接成一个新数据集；3.12 保存写回同一文件、另存为、未保存标记“●”、单独保存单个实验；3.13 多层分组（最多 6 层，展开/叠加、组合曲线与交叉表、每层独立框线与配色）和孔板布局复用；3.15 选孔视觉减淡、每层默认 6 个预设分组勾选赋组、顶部固定添加预设组按钮、四边多轨道外置标注与分半板支持、迷你孔板单层/叠加/分拆视图、数据比较叠层细分、项目追加/替换打开、拼接点与时间窗阴影显示开关；3.16 交叉表跟随「显示」（均值 ± SD / SEM / CV% / 中位数）与「显示列…」勾选的全部参数，复制与导出 CSV 拆为独立均值与 SD 列；3.17 单独导出孔板布局（SVG/PNG/PDF/Excel 带括号标注）、一步生成 PDF 报告、拼接曲线连续显示、实验备注编辑器；3.18 PDF 版式、7 种热图配色（可反转）、名称列默认隐藏、按分组层的统计与交叉表，以及 Windows 桌面版；3.19 可以打开 Plate Kinetics Live 的实验文件；已分组的孔要换组须先去掉原来的 ✓，误点不会把孔挪走；清除标注、恢复默认、关闭数据集、关掉有内容的对话框之前先问，撤销会说明撤销了什么；导出严格按所选的孔和分组层（交叉表加“未分组”列和 n、分组组合表）；CSV 里会被当成公式的文字加了保护；更新版本保存的项目文件会被拒绝；3.20 统一成一种文件 `.pkd`（项目和 Plate Kinetics Live 的实验文件，单独打开一个实验时分析存回这个文件），数据集放到左侧栏（可拖动排序、打开收起），分析设置在顶部，可以新建孔板排版（在没有数据的孔板上命名、分组、多层叠加，再导入数据、存进布局库或导出打印），布局库保存所有分组层；3.21 选孔可跳过没数据的孔，“只显示有数据的范围”只画 384 孔板上有数据的那一块（不会比整块孔板高），保存按钮显示是否都已保存，全部布局一次导出、导入，一键关闭全部或其他数据集，页面和程序用同一个版本号；3.22 保存只存当前数据集所在的文件，旁边的箭头里有另存为、全部保存、全部存成一个项目文件，列表里有没存内容的数据集前面显示圆点，不会用项目覆盖实验文件；3.23 按全套桌面软件规范大改：设置中心（所有设置集中在一处，能搜索，每项有说明、改过的标记和“恢复默认”，能导出导入；分析设置写明值来自程序默认、这台电脑还是这个项目），Fluent 风格的浅色、深色和高对比度，强调色和紧凑程度可以自己选，开始页（最近文件可固定），命令面板 Ctrl+K、查找 Ctrl+F、打印 Ctrl+P、快捷键一览 Ctrl+/ 并可改键、右键菜单，所有改动都能撤销，坏文件能读多少读多少，崩溃后自己选要恢复哪些，全部操作能只用键盘完成，中英文完整；3.24 新的封面（四种开始方式，可以拖放文件，示例只在选它时打开）、孔板能显示每个孔在某一时间的数值（拖曲线图上的竖线、输入时间或点“回放”）、白板（不显示分组颜色）、拖动选孔不再卡在缝里、热图的数字不再和孔名叠在一起。

</details>
