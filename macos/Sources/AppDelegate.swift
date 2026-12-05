// The program: its start (folders, log, settings, the window), the files macOS hands it (a double-click in Finder, a
// file dropped on its Dock icon, "Open With"), the menu bar in the language of the page, and its end (the page asked
// about unsaved work first).
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var shell: Shell?
    var selfTest: SelfTest?
    private var waiting: [URL] = []
    private var runningMark: URL { AppInfo.dataFolder.appendingPathComponent("running.mark") }
    // (a menu made new with every menu bar: a menu that is already the submenu of an item cannot be given to another -
    // AppKit throws, and an exception inside a task leaves Swift's concurrency in a state that crashes WebKit later)
    private var recentMenu = NSMenu()
    private var menuChinese: Bool?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // (files given at the start arrive before the window is there: they wait for it)
        try? FileManager.default.createDirectory(at: AppInfo.dataFolder, withIntermediateDirectories: true)
        Log.open(AppInfo.logFolder.appendingPathComponent("analysis.log"))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = ProgramSettings(file: AppInfo.dataFolder.appendingPathComponent("settings.json"))
        Log.verbose = settings.verbose || Log.echo       // (the self-test: the detailed log)
        Log.info(AppInfo.name + " " + AppInfo.version + " starts (macOS " + ProcessInfo.processInfo.operatingSystemVersionString + ")")
        // the last run did not end cleanly (it crashed, or was stopped): the page says so once
        let unclean = FileManager.default.fileExists(atPath: runningMark.path)
        if unclean { Log.warning("the program did not end cleanly the last time") }
        try? Clock.now().write(to: runningMark, atomically: true, encoding: .utf8)

        Log.detail("the window is made")
        let shell = Shell(settings: settings)
        shell.lastRunUnclean = unclean
        shell.onLanguage = { [weak self] in if let self = self, self.menuChinese != Lang.chinese { self.buildMenu() } }
        shell.onRecent = { [weak self] in self?.fillRecentMenu() }
        self.shell = shell
        buildMenu()
        if let test = selfTest { shell.automation = test; test.begin(shell) }
        shell.start()
        if !waiting.isEmpty { shell.open(waiting); waiting = [] }
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter { $0.isFileURL }
        guard !files.isEmpty else { return }
        if let shell = shell { shell.open(files) } else { waiting += files }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let shell = shell, !shell.left else { return .terminateNow }
        shell.leave { ok in NSApp.reply(toApplicationShouldTerminate: ok) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        shell?.flush()
        try? FileManager.default.removeItem(at: runningMark)
        Log.info("the program ends")
        Log.flush()
    }

    /// The end of a self-test: the same way out as a user's Quit, then the exit code.
    func endTest(_ code: Int32) {
        guard let shell = shell else { exit(code) }
        shell.leave { _ in
            shell.flush()
            try? FileManager.default.removeItem(at: self.runningMark)
            Log.flush()
            exit(code)
        }
    }

    // ---- the menu bar (in the page's language; commands of the page press its own keys, which the user may change)

    func buildMenu() {
        menuChinese = Lang.chinese
        recentMenu = NSMenu()
        let main = NSMenu()
        let name = AppInfo.name

        let app = NSMenu(title: name)
        app.addItem(item(T("关于 ", "About ") + name, #selector(showAbout)))
        app.addItem(item(T("检查更新…", "Check for Updates…"), #selector(checkUpdates)))
        app.addItem(.separator())
        app.addItem(item(T("设置…", "Settings…"), #selector(pageCommand(_:)), ",", tag: "settings"))
        app.addItem(.separator())
        let services = NSMenu()
        let servicesItem = NSMenuItem(title: T("服务", "Services"), action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        NSApp.servicesMenu = services
        app.addItem(servicesItem)
        app.addItem(.separator())
        app.addItem(item(T("隐藏 ", "Hide ") + name, #selector(NSApplication.hide(_:)), "h"))
        let others = item(T("隐藏其他", "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(others)
        app.addItem(item(T("全部显示", "Show All"), #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(.separator())
        app.addItem(item(T("退出 ", "Quit ") + name, #selector(NSApplication.terminate(_:)), "q"))
        add(app, to: main)

        let file = NSMenu(title: T("文件", "File"))
        file.addItem(item(T("打开项目…", "Open Project…"), #selector(openProject), "o"))
        file.addItem(item(T("导入数据文件或文件夹…", "Import Data Files or Folder…"), #selector(importData)))
        let recent = NSMenuItem(title: T("最近打开", "Open Recent"), action: nil, keyEquivalent: "")
        recent.submenu = recentMenu
        file.addItem(recent)
        file.addItem(.separator())
        file.addItem(item(T("保存", "Save"), #selector(pageCommand(_:)), "s", tag: "save"))
        let saveAs = item(T("另存为…", "Save As…"), #selector(pageCommand(_:)), "s", tag: "saveAs")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(saveAs)
        let saveAll = item(T("全部保存", "Save All"), #selector(pageCommand(_:)), "s", tag: "saveAll")
        saveAll.keyEquivalentModifierMask = [.command, .option]
        file.addItem(saveAll)
        file.addItem(.separator())
        file.addItem(item(T("导出数据…", "Export Data…"), #selector(pageCommand(_:)), "e", tag: "export"))
        file.addItem(item(T("打印…", "Print…"), #selector(pageCommand(_:)), "p", tag: "print"))
        file.addItem(.separator())
        file.addItem(item(T("关闭数据集", "Close Dataset"), #selector(pageCommand(_:)), "w", tag: "closeDs"))
        let close = item(T("关闭窗口", "Close Window"), #selector(NSWindow.performClose(_:)), "w")
        close.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(close)
        add(file, to: main)

        let edit = NSMenu(title: T("编辑", "Edit"))
        // (Undo and Redo as macOS has them: the page takes ⌘Z itself for its own undo, a text field keeps its own)
        edit.addItem(item(T("撤销", "Undo"), Selector(("undo:")), "z"))
        let redo = item(T("重做", "Redo"), Selector(("redo:")), "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(item(T("剪切", "Cut"), #selector(NSText.cut(_:)), "x"))
        edit.addItem(item(T("拷贝", "Copy"), #selector(NSText.copy(_:)), "c"))
        edit.addItem(item(T("粘贴", "Paste"), #selector(NSText.paste(_:)), "v"))
        edit.addItem(item(T("全选", "Select All"), #selector(NSText.selectAll(_:)), "a"))
        edit.addItem(.separator())
        edit.addItem(item(T("查找…", "Find…"), #selector(pageCommand(_:)), "f", tag: "find"))
        edit.addItem(item(T("命令面板…", "Command Palette…"), #selector(pageCommand(_:)), "k", tag: "palette"))
        add(edit, to: main)

        let view = NSMenu(title: T("显示", "View"))
        view.addItem(item(T("放大", "Zoom In"), #selector(zoomIn), "+"))
        view.addItem(item(T("缩小", "Zoom Out"), #selector(zoomOut), "-"))
        view.addItem(item(T("实际大小", "Actual Size"), #selector(zoomReset), "0"))
        view.addItem(.separator())
        let full = item(T("进入全屏幕", "Enter Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f")
        full.keyEquivalentModifierMask = [.command, .control]
        view.addItem(full)
        add(view, to: main)

        let window = NSMenu(title: T("窗口", "Window"))
        window.addItem(item(T("最小化", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"))
        window.addItem(item(T("缩放", "Zoom"), #selector(NSWindow.performZoom(_:))))
        window.addItem(.separator())
        window.addItem(item(T("前置全部窗口", "Bring All to Front"), #selector(NSApplication.arrangeInFront(_:))))
        add(window, to: main)
        NSApp.windowsMenu = window

        let help = NSMenu(title: T("帮助", "Help"))
        help.addItem(item(name + T(" 帮助", " Help"), #selector(pageCommand(_:)), "?", tag: "help"))
        help.addItem(item(T("键盘快捷键", "Keyboard Shortcuts"), #selector(pageCommand(_:)), "/", tag: "keys"))
        help.addItem(.separator())
        help.addItem(item(T("网页版 kinetics.synsaa.com", "Website kinetics.synsaa.com"), #selector(openWebsite)))
        help.addItem(item(T("源代码和版本（GitHub）", "Source and releases (GitHub)"), #selector(openReleases)))
        add(help, to: main)
        NSApp.helpMenu = help

        NSApp.mainMenu = main
        fillRecentMenu()
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "", tag: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if let tag = tag { i.representedObject = tag }
        if action == #selector(pageCommand(_:)) || action == #selector(showAbout) || action == #selector(checkUpdates)
            || action == #selector(openProject) || action == #selector(importData) || action == #selector(zoomIn) || action == #selector(zoomOut)
            || action == #selector(zoomReset) || action == #selector(openWebsite) || action == #selector(openReleases) { i.target = self }
        return i
    }

    private func add(_ menu: NSMenu, to main: NSMenu) {
        let holder = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        main.addItem(holder)
    }

    func fillRecentMenu() {
        recentMenu.removeAllItems()
        let list = shell?.loadRecent() ?? []
        for r in list {
            let url = URL(fileURLWithPath: r.path)
            let i = NSMenuItem(title: (r.pinned ? "📌 " : "") + url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = r.path
            i.toolTip = r.path
            i.isEnabled = FileManager.default.fileExists(atPath: r.path)
            recentMenu.addItem(i)
        }
        if !list.isEmpty { recentMenu.addItem(.separator()) }
        let clear = NSMenuItem(title: T("清除菜单", "Clear Menu"), action: list.isEmpty ? nil : #selector(clearRecent), keyEquivalent: "")
        clear.target = self
        recentMenu.addItem(clear)
        recentMenu.autoenablesItems = false
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        shell?.open([URL(fileURLWithPath: path)])
    }

    @objc private func clearRecent() { shell?.clearRecent() }

    /// A command of the page: its own keys pressed (the page's settings may give it other keys than the menu shows).
    @objc private func pageCommand(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let shell = shell else { return }
        shell.window.makeKeyAndOrderFront(nil)
        shell.webView.evaluateJavaScript("window.__pkShell ? window.__pkShell.press(" + JSON.write(.string(id)) + ") : false", completionHandler: nil)
    }

    @objc private func showAbout() {
        shell?.webView.evaluateJavaScript("window.__pkShell ? window.__pkShell.click('btnOffline') : false", completionHandler: nil)
    }

    @objc private func checkUpdates() {
        shell?.checkUpdate(manual: true)
        showAbout()
    }

    @objc private func openProject() { shell?.pickProjectFile() }
    @objc private func importData() { shell?.pickDataFiles() }
    @objc private func zoomIn() { if let s = shell { s.applyZoomStep(0.1) } }
    @objc private func zoomOut() { if let s = shell { s.applyZoomStep(-0.1) } }
    @objc private func zoomReset() { shell?.applyZoom(1) }
    @objc private func openWebsite() { shell?.openExternally(URL(string: "https://kinetics.synsaa.com/")!) }
    @objc private func openReleases() { shell?.openExternally(URL(string: "https://github.com/" + AppInfo.repository + "/releases")!) }
}

extension Shell {
    func applyZoomStep(_ d: Double) { applyZoom(Double(webView.pageZoom) + d) }
}
