# Plate Kinetics Analysis

**English** · [中文](README.zh-CN.md)

**Version 3.25.0** · hx_mao · MIT license

Analyze kinetic curves from 96- and 384-well plates: import instrument files and spreadsheets, group the wells (in several
layers if needed), calculate lag time, T50 and other curve parameters, compare groups with statistical tests, and export
figures, tables and reports. The whole application is one HTML file that runs in the browser, also offline, and as a
Windows desktop program.

## Links

| What | Address |
| --- | --- |
| Use it in the browser (nothing to install) | https://kinetics.synsaa.com/ |
| Download the latest version (Windows desktop program, portable zip, one-file HTML for offline use) | https://github.com/hengxu2010/plate-kinetics-analysis/releases/latest |
| All versions and what changed | https://github.com/hengxu2010/plate-kinetics-analysis/releases |
| Report a problem or ask a question | https://github.com/hengxu2010/plate-kinetics-analysis/issues |
| Cite this software (DOI) | https://doi.org/10.13140/RG.2.2.10226.06081 |
| Project home page | https://synsaa.com/ |
| Plate Kinetics Live, the program that records BMG plate-reader runs live | https://github.com/hengxu2010/plate-kinetics-live |

## Download

| File ([release v3.25.0](https://github.com/hengxu2010/plate-kinetics-analysis/releases/tag/v3.25.0)) | What it is |
| --- | --- |
| `PlateKineticsAnalysis_v3.25.0.html` | The whole application in one HTML file: open it in a current desktop browser, also offline. In this repository it is `PlateKineticsAnalysis.html`. |
| `PlateKineticsAnalysis-Setup.exe` | Windows desktop program (installer). Opens `.pkd` files (projects, and the experiment files of Plate Kinetics Live) and project files of before (`.json`, `.pkproj`); checks this repository for updates and installs one only when its SHA-256 matches `SHA256SUMS.txt`. |
| `PlateKineticsAnalysis-portable.zip` | The same desktop program, without installing |
| `SHA256SUMS.txt` | SHA-256 of the files above |

The [website](https://kinetics.synsaa.com/) runs the same version as of 2026-12-04; it is maintained separately and may later run a newer one.

## Screenshots

Simulated data only: the application's own example data (“Try the example data”, with its example groups) and a simulated
384-well plate.

### 1. Start

[![Start: four ways to start, a place to drop files, the first steps and what is new](docs/screenshots/en/00-start.png)](docs/screenshots/en/00-start.png)

What you see while nothing is open: four ways to start (import data, open a project or experiment file, a new plate layout, the example data), a place to drop files, the first steps and what is new in this version.

### 2. Overview

[![Overview: curve thumbnails, group mean curves and group statistics](docs/screenshots/en/01-overview.png)](docs/screenshots/en/01-overview.png)

The example data: curve thumbnails in every well, group mean curves with ± SD bands, and the group statistics (positive wells, group call, lag time, T50 …).

### 3. Import

[![Import: a file recognized, with its layout and a preview](docs/screenshots/en/02-import.png)](docs/screenshots/en/02-import.png)

A table file of a 384-well plate recognized on its own: its layout, the wells, time points and reading interval, and a preview to check before importing. Without measurement data yet, a new plate layout can be named and grouped first.

### 4. Heat map and curve parameters

[![Lag-time heat map, the curves of the selected wells and their parameters](docs/screenshots/en/03-heatmap-parameters.png)](docs/screenshots/en/03-heatmap-parameters.png)

Lag-time heat map of the plate (“—”: no value); the curves of the selected wells and their per-well parameters (lag time, T50, maximum fluorescence, time to plateau, maximum slope …).

### 5. The value at a time

[![Each well's value at 10 h written into the well and colored on one scale](docs/screenshots/en/06-value-at-a-time.png)](docs/screenshots/en/06-value-at-a-time.png)

“Wells: value at a time”: each well shows its value at one time (here 10 h) and is colored by it, on one scale over the whole run. Drag the line on the chart, type the time under the plate, or let Replay run it through the run.

### 6. Grouping layers and the cross table

[![384-well plate in two grouping layers, sample and dilution, with the cross table](docs/screenshots/en/04-layers-cross-table.png)](docs/screenshots/en/04-layers-cross-table.png)

A 384-well plate grouped in two layers, Sample and Dilution, stacked on the plate with the lag-time heat map; group mean curves by dilution; the cross table Sample × Dilution of the lag time (positive / valid wells, mean ± SD).

### 7. Group comparison

[![Comparison plot: every well of each group, mean ± SD, wells without a rise marked](docs/screenshots/en/05-group-comparison.png)](docs/screenshots/en/05-group-comparison.png)

The lag time of every well of each group, mean ± SD; under the axis the wells with a value / all valid wells, above the plot the wells that did not rise (△). Significance tests are added with “Significance tests…”.

## Features

- **Import** Excel workbooks (XLSX, XLSM, XLSB, XLS, ODS), CSV and text tables, or paste a table; native QPS, QPSX, Bio-Rad PCRD and BMG RUC files; the `.pkd` experiment files of Plate Kinetics Live. Common layouts, wells, channels and time are recognized; several files at once, each channel separately.
- **Plates and groups**: 96 or 384 wells; sample names, replicate groups, colors, excluded wells; up to six grouping layers (e.g. sample, dilution, replicate) shown one at a time, stacked or side by side; frames and reusable plate layouts.
- **Curve parameters**: baseline, maximum signal, lag time, T50, time to plateau, maximum slope, area under the curve and Fmax/F0, with configurable definitions and time windows; threshold and cut-off lines can be dragged on the chart; one set of settings for all datasets or one per dataset.
- **Statistics**: group statistics (mean ± SD, SEM, CV% or median), the cross table of two layers, and a comparison plot with Welch's t-test, the Mann–Whitney U test or Fisher's exact test, against a control or between all pairs, Holm- or Bonferroni-adjusted.
- **Export and projects**: SVG/PNG figures, the plate layout, Excel workbooks, CSV tables, HTML and PDF reports; projects saved and reopened as files; two datasets of the same plate can be spliced into one.
- English and Chinese; light and dark themes.

## Quick start

1. Open the [website](https://kinetics.synsaa.com/), or download `PlateKineticsAnalysis_v3.25.0.html` from the [release](https://github.com/hengxu2010/plate-kinetics-analysis/releases/tag/v3.25.0) and open it in a current desktop browser (on Windows you can install the desktop program instead).
2. Select **Import data** and choose your instrument export or spreadsheet.
3. Check the detected data block, channel, wells and time unit in the preview. When the file has cycle numbers but no sampling times, enter the real reading interval.
4. Name and group the wells, check the excluded wells, and choose the analysis settings.
5. Look at the curves and results, then export figures, tables or a report. Save the project to go on later.

Recognition covers the implemented file layouts: check the import preview when you work with a new instrument or export format.

## Local analysis and shared rooms

Importing and analyzing happen in the browser; nothing is uploaded. Creating or editing a shared room sends the selected project data to the collaboration server. Shared rooms need a compatible server under `/api/collab/`, which is not part of this release; opened from a file or hosted as a static page, the application offers the standalone analysis.

## Citation

hx_mao (2026). *Plate Kinetics Analysis* (Version 3.25.0) [Computer software]. https://doi.org/10.13140/RG.2.2.10226.06081

The DOI was registered with version 3.5.1: [ResearchGate software record](https://www.researchgate.net/publication/417781156) · [Fixed v3.5.1 release](https://github.com/hengxu2010/plate-kinetics-analysis/releases/tag/v3.5.1).
Machine-readable citation metadata is in [`CITATION.cff`](CITATION.cff).

## License

The original application code is released under the [MIT license](LICENSE), copyright hx_mao. The bundled SheetJS Community Edition 0.20.3 keeps its Apache License 2.0 terms and notices, included in `PlateKineticsAnalysis.html`; the Windows desktop program also carries Microsoft's Edge WebView2 SDK files under their own license. See [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt).

When you report an issue, please give the version, the browser and the steps to reproduce it; remove anything that should not be public from example data.

<details>
<summary>Version history since 3.5.1</summary>

- **3.6** – analysis settings as a strip opened from the top bar; refreshed layout.
- **3.7** – quick grouping of the selected wells with data; the app can save itself as one HTML file for offline use (click the version badge).
- **3.8** – draggable threshold and cut-off lines; choice of the parameter markers shown on the chart; notes per dataset; positive wells keep their group color.
- **3.9.0** – analysis settings for all datasets alike or for each dataset separately.
- **3.9.1** – fixes: import (a title above the header, named wells among plain well ids, decimal commas, remark rows naming wells), statistics notes (median bounds, wells left out of the U test, the threshold used), the threshold and cut-off lines in exported figures, a warning when a negative control rises, exports of all datasets with their own settings, a slow start keeping the saved session, autosave retrying after a failure, and checks on shared-room data.
- **3.10** – more reliable file import; plate frame lines; several groups selected at once; group names can be removed; click a row or column label to select its wells; well selection and grouping in one panel; wide or square charts; exports name their source.
- **3.11** – splice: join two datasets of the same plate into a new one (wells matched by position, by actual time or back to back, the join marked by a dashed line that can be hidden); the original datasets stay unchanged.
- **3.12** – save model: Save writes back to the same project file (File System Access API), Save as (`Ctrl+Shift+S`), unsaved dot marker (`●`), and save a single experiment.
- **3.13** – grouping layers (up to 6 layers per plate: e.g., Sample, Dilution, Replicate) with Expand/Stack views, combinations, cross-tab statistics, per-layer frames and palettes, and reusable plate layouts.
- **3.15** – softer well-selection highlight, 6 default preset groups per layer with tick-to-assign checkboxes and stationary top `+ Add preset group`, 4-side multi-track outer margin labels (supporting partial/split plates and block badges), `Single | Stack | Split` mini-plates, comparison-plot stacked subdivision by a second layer, compact well-naming popover, Add-vs-Replace modal when opening a project, and visibility toggles for splice points and time-window shading.
- **3.16** – cross table follows the selected spread mode (mean ± SD / SEM / CV% / median) and chosen parameter columns, and exports separate mean and SD columns to copy/CSV.
- **3.17** – plate layout export on its own (SVG/PNG/PDF/Excel with brackets), PDF report in one step, continuous splice curves, a better notes editor.
- **3.18** – PDF layout and proportions, seven heat-map palettes (reversible), the Name column hidden by default, statistics and the cross table per grouping layer; a Windows desktop program (see below).
- **3.19** – opens the experiment files of Plate Kinetics Live; changing the group of grouped wells takes two steps (take off the old tick first), so a stray click never moves wells; questions before actions that replace or discard work (Clear labels, Reset to defaults, closing a dataset, leaving a dialog with content) and undo that says what it undoes; exports keep to the wells and layers chosen (cross table with a "not grouped" column and n, a sheet of layer combinations); CSV cells that would run as formulas are protected; a project of a newer format is refused.
- **3.20** – one file type, `.pkd`: projects (README.txt and project.json, a zip) and the experiment files of Plate Kinetics Live, whose analysis is saved back into them when one is opened alone; datasets in a side bar (drag to sort, open or closed) and the analysis settings at the top; new plate layouts - a plate without data to name and group, several grouping layers too, then import the data into it, save it to the layouts or export it - and saved layouts keep every grouping layer.
- **3.21** – selecting wells can skip the empty ones, and "Data range only" shows just the part of a 384-well plate that has data (never taller than the whole plate); Save says whether everything is saved; all plate layouts exported to and imported from one file; close all datasets, or all but the one in view, at once; one version number for the page and the programs.
- **3.22** – Save saves the file of the dataset in front; the arrow beside it has Save as…, Save all and Save all in one project file…; each dataset in the list shows "●" while something of it is in no file; a project is never saved over an experiment file.
- **3.23** – built to a full desktop software standard: a settings center (every setting in one place, searchable, each with what it does, a mark when changed and Reset; export and import; analysis settings say whether they come from the defaults, this PC or the project); the Fluent look in light, dark and high contrast with the accent colour and density of your choice; a start page with pinned recent files; the command palette (Ctrl+K), Find (Ctrl+F), Print (Ctrl+P), the key list (Ctrl+/) with keys you can change, and right-click menus; undo for every change; a damaged file is read as far as it goes; after a crash you choose what to recover; everything can be done by keyboard, and every text is in English and Chinese.
- **3.24** – a new cover with four ways to start and a place to drop files; the example opens only when you choose it; the plate can show each well's value at a time (drag the line on the chart, type the time, or let Replay run it), and can be a white plate without the colours of the groups; a drag over the wells no longer gets stuck in the gaps; the numbers of the heat maps no longer lie over the names of the wells.
- **3.24.2 – 3.24.3** – the website's new address https://kinetics.synsaa.com/; numbers in small wells of a 96-well plate fit the well (a low well shows the number alone); a time set by typing, the arrow keys or Replay is kept, as a drag of the line was; the white plate with stacked layers keeps the switch for the frames of every layer; full screen shows how to leave it, and the program no longer starts in full screen.
- **3.25** – no call for a well above a fixed or negative-control threshold from its first reading; T50 on the rise to the maximum; "!" on numbers to read with care (still rising at the end, a baseline that is not flat); negative and positive controls with a run check, an optional Inconclusive group call, analysis presets; "n too small" instead of "ns" where a test cannot reach 0.05, the 95% confidence interval of Welch's t-test, the comparison plot with SD, SEM or median and "Copy values" for Prism or Excel, the log SD50 (Spearman–Kärber) of a dilution series; clock times like 0:30 checked at the import and import notes kept with the data; a list of wells can be pasted; one "Display options" button for the chart, figure sizes in cm and text in pt, all datasets in one table, page numbers in reports; the manual on the web (Help and F1 on the website); how to cite the program in About.

</details>
