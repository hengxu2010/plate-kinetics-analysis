# Plate Kinetics Analysis for macOS

The kinetic-curve analysis of [kinetics.synsaa.com](https://kinetics.synsaa.com/) and of the Windows desktop program, as a
program of its own on a Mac: the same analysis page (one HTML file, the same version number), in a Mac window that opens
and saves files directly.

*中文说明在下面。*

## Install

- macOS 12 (Monterey) or later, on an Intel Mac or a Mac with an Apple chip (one program for both).
- Download `PlateKineticsAnalysis-macOS.zip` from the release page, double-click it, and drag
  **Plate Kinetics Analysis** into **Applications**.
- Optional check of the download (Terminal): `shasum -a 256 PlateKineticsAnalysis-macOS.zip` must print the number given
  in the release's `SHA256SUMS.txt`.

### The first start (once)

The program is free and open source and is not signed by a paid Apple developer account, so macOS asks once:

1. Double-click **Plate Kinetics Analysis**. macOS says it cannot verify the program: click **Done** (not "Move to Trash").
2. Open **System Settings → Privacy & Security**, scroll down to **Security**: "Plate Kinetics Analysis was blocked…" -
   click **Open Anyway**, enter your password, then **Open**.

From then on it opens with a double-click like any program. (macOS 14 and earlier: you can also right-click the program
→ **Open** → **Open**.) Some institutes' managed Macs do not allow this at all; there, use the website.

## What it does

- Everything of the analysis page: import of plate-reader and qPCR tables, curves, groups, analysis settings, results,
  exports.
- Double-click a `.pkd` file (an experiment file of Plate Kinetics Live, or a project) to open it; **Save** (⌘S) writes the
  analysis back into that file - the measured data byte for byte, the version before kept as a hidden `.bak`; **Save As…**,
  projects, recent files (File → Open Recent, and the start page).
- Exports and reports go where you choose; PDF reports (A4 or Letter); printing with the Mac's print dialog.
- The Mac's menus and keys (⌘ instead of Ctrl), full screen, zoom (⌘+ / ⌘−), dark mode, Chinese and English.
- Updates: it asks GitHub for the newest version number (Settings → Updates; "Offline" stops all network use). "Update
  now" downloads the new version, checks its SHA-256 and replaces the program when it is in a folder your account may
  change (Applications, for an administrator); otherwise it opens the release page.
- Not in it: the instrument program Plate Kinetics Live (it runs on the instrument PCs with Windows), the command-line
  export, going back to the version before, and the Mac App Store.

Your data stay on your Mac. The program keeps its own small files in `~/Library/Application Support/Plate Kinetics
Analysis` (settings, recent files, a copy of the open session) and its log in `~/Library/Logs/Plate Kinetics Analysis`.
To remove it: drag it to the Trash, and delete those two folders if you like.

## For developers

- `Sources/` the program (Swift, AppKit and WebKit; no other library); `Resources/bridge.js` makes the page talk to this
  window with the same messages as the Windows program (WebView2), so the page is not changed for the Mac;
  `Resources/Info.plist` the program's description and its file types (`.pkd`).
- `build.sh <PlateKineticsAnalysis.html> [<out>]` builds and packs the program on a Mac (Xcode or its command line tools).
- `ci/macos.yml` is the GitHub Actions workflow (`.github/workflows/macos.yml` in the repository; this folder is `macos/`
  there): it builds on GitHub's Mac machines and runs the program's self-test (`--self-test=<folder> --phase=1`, then
  `--phase=2`; made-up data only) on an Apple-chip Mac (macOS 15), an Intel Mac (macOS 15) and macOS 26, keeping the
  screenshots, PDFs and results.
- `test/bridge-check.js` checks the bridge with the real page in a headless Edge on Windows (inside the SAAControl
  project).

MIT License (see `LICENSE`).

---

# 孔板动力学分析 Mac 版

网站 [kinetics.synsaa.com](https://kinetics.synsaa.com/) 和 Windows 桌面版里的孔板动力学分析，做成 Mac 上的独立程序：
同一个分析页面（同一个 HTML 文件、同一个版本号），装在 Mac 窗口里，能直接打开和保存文件。

## 安装

- macOS 12（Monterey）或更新版本；Intel 芯片和苹果芯片的 Mac 都能用（同一个程序）。
- 从发布页下载 `PlateKineticsAnalysis-macOS.zip`，双击解压，把 **Plate Kinetics Analysis** 拖进“应用程序”文件夹。
- 想核对下载的文件（可选，在“终端”里）：`shasum -a 256 PlateKineticsAnalysis-macOS.zip` 打出来的数字要和发布页
  `SHA256SUMS.txt` 里的一样。

### 第一次打开（只需要一次）

程序免费开源，没有用付费的苹果开发者账号签名，所以 macOS 第一次会拦一下：

1. 双击 **Plate Kinetics Analysis**，macOS 提示无法验证这个程序：点 **完成**（不要点“移到废纸篓”）。
2. 打开 **系统设置 → 隐私与安全性**，往下拉到“安全性”，看到“已阻止 Plate Kinetics Analysis…”，点 **仍要打开**，
   输入电脑密码，再点 **打开**。

以后就和别的程序一样双击打开。（macOS 14 及更早：也可以右键点程序 → **打开** → **打开**。）有些单位统一管理的 Mac
完全不允许这样打开，那就用网站版。

## 能做什么

- 分析页面的全部功能：导入酶标仪和 qPCR 的表格、曲线、分组、分析设置、结果、导出。
- 双击 `.pkd` 文件（Plate Kinetics Live 的实验文件，或项目文件）就能打开；**保存**（⌘S）把分析写回这个文件——
  原始数据一个字节不动，上一版留在隐藏的 `.bak` 里；**另存为…**、项目文件、最近打开（文件 → 最近打开，以及开始页）。
- 导出和报告存到你选的地方；PDF 报告（A4 或 Letter）；用 Mac 的打印对话框打印。
- Mac 的菜单和快捷键（用 ⌘ 代替 Ctrl）、全屏、缩放（⌘+ / ⌘−）、深色模式、中文和英文。
- 更新：程序会到 GitHub 查最新版本号（设置 → 更新；打开“离线”就完全不联网）。“立即更新”会下载新版本、核对
  SHA-256，程序在你的账户能修改的文件夹里（管理员账户的“应用程序”文件夹）时直接替换；否则打开发布页让你自己下载。
- 没有的：仪器记录程序 Plate Kinetics Live（它只在仪器电脑的 Windows 上用）、命令行批量导出、退回上一版、Mac App Store。

数据只在你的 Mac 上。程序自己的小文件在 `~/Library/Application Support/Plate Kinetics Analysis`（设置、最近打开的文件、
打开着的工作的备份），日志在 `~/Library/Logs/Plate Kinetics Analysis`。卸载：把程序拖进废纸篓，愿意的话再删掉这两个文件夹。
