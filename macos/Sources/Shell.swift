// The program's window: the analysis page in a web view (WebKit), served from the program's own files at
// pkapp://localhost/PlateKineticsAnalysis.html (no port, no server; "localhost" counts as a secure place), and everything the page asks of its desktop program -
// the same messages as the Windows program's window (MainWindow.cs), so the page is the same file everywhere:
//   page -> window   pageReady, language, pickProjectFile, pickDataFiles, openRecent, revealFile, pinRecent, removeRecent,
//                    recentMax, clearRecent, saveProjectFile, saveAnalysisTo, saveExperimentAs, autosaveWrite, exportPdf,
//                    zoom, toggleFullscreen, attention, checkUpdate, installUpdate, dismissUpdate, cancelUpdate,
//                    setAutoUpdate, api, openLogFolder, openSettingsFile, packReport, clearCache, rollback
//                    (and of the bridge, bridge.js: download, printHtml)
//   window -> page   recentFiles, openLocalBatch, openRecentFailed, projectSaved, analysisSaved, downloadSaved,
//                    pdfExported, updateInfo, apiResult, fullscreenChanged, zoomChanged, autosaveRestored, systemLook,
//                    lastRunEnded, reportPacked, reportPreview, cacheCleared, updatedTo, rolledBack
// What the page asks is not believed - it shows data from files of other people: the window writes without a dialog
// only into files it handed out itself (Grants), opens and shows in Finder only files of its own lists, hands only web
// and mail links to the system, and installs only the update its own check found.
import AppKit
import WebKit
import UniformTypeIdentifiers

/// The self-test answers the dialogs it cannot click, and watches what the window tells the page.
@MainActor protocol ShellAutomation: AnyObject {
    func savePath(purpose: String, suggested: String) -> URL?
    func openPaths(purpose: String) -> [URL]?
    func answer(purpose: String, buttons: [String]) -> Int
    func posted(_ message: JValue)
    func printTarget() -> URL?
    func external(_ url: URL)
}

/// The files this window handed to the page (it opened them, or the user chose them in one of its Save dialogs): only
/// those are written without asking; each as the window last read or wrote it (a save asks first when someone else
/// changed it since).
@MainActor final class Grants {
    private var paths = Set<String>(), projects = Set<String>(), experiments = Set<String>()
    private var stamps: [String: (Int64, Double)] = [:]

    static func key(_ path: String?) -> String {
        guard let p = path, !p.isEmpty else { return "" }
        return URL(fileURLWithPath: p).standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
    }
    static func same(_ a: String?, _ b: String?) -> Bool { let k = key(a); return !k.isEmpty && k == key(b) }
    static func isProjectFile(_ path: String?) -> Bool { ["pkproj", "pka", "json"].contains(URL(fileURLWithPath: path ?? "").pathExtension.lowercased()) }

    func grant(_ path: String) { let k = Grants.key(path); guard !k.isEmpty else { return }; paths.insert(k); stamp(path) }
    func grantExperiment(_ path: String) { let k = Grants.key(path); guard !k.isEmpty else { return }; paths.insert(k); experiments.insert(k); stamp(path) }
    func grantProject(_ path: String) { let k = Grants.key(path); guard !k.isEmpty else { return }; paths.insert(k); projects.insert(k); experiments.remove(k); stamp(path) }
    func granted(_ path: String?) -> Bool { let k = Grants.key(path); return !k.isEmpty && paths.contains(k) }
    func mayWriteAnalysis(_ path: String?) -> Bool { experiments.contains(Grants.key(path)) }
    func mayWrite(_ path: String?) -> Bool { granted(path) && (Grants.isProjectFile(path) || projects.contains(Grants.key(path))) }

    private static func stampOf(_ path: String) -> (Int64, Double)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        let size = (a[.size] as? NSNumber)?.int64Value ?? -1
        let time = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return (size, time)
    }
    func stamp(_ path: String) {
        let k = Grants.key(path)
        if let s = Grants.stampOf(path) { stamps[k] = s } else { stamps.removeValue(forKey: k) }
    }
    func changedSince(_ path: String) -> Bool {
        guard let now = Grants.stampOf(path), let noted = stamps[Grants.key(path)] else { return false }
        return noted.0 != now.0 || noted.1 != now.1
    }
}

/// The page's copy of its session (autosave.json): always the latest text, written by one worker in the background.
final class LatestFile: @unchecked Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "autosave")
    private let lock = NSLock()
    private var waiting: String?
    private var working = false

    init(_ url: URL) { self.url = url }

    func write(_ text: String?) {
        guard let text = text, !text.isEmpty else { return }
        lock.lock()
        waiting = text
        let start = !working
        working = true
        lock.unlock()
        if start { queue.async { self.work() } }
    }

    private func work() {
        while true {
            lock.lock()
            guard let text = waiting else { working = false; lock.unlock(); return }
            waiting = nil
            lock.unlock()
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: url, options: .atomic)
            } catch { Log.warning("the copy of the session could not be written (" + error.localizedDescription + ")") }
        }
    }

    /// Waits until what was given is written, that long at most.
    @discardableResult func complete(_ seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            lock.lock()
            let busy = working
            lock.unlock()
            if !busy { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return false
    }
}

/// The page, served from the program's own files (Resources/web/PlateKineticsAnalysis.html). No script from the
/// internet runs in it (as in the Windows program).
@MainActor final class PageServer: NSObject, WKURLSchemeHandler {
    private var page: Data?

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let url = urlSchemeTask.request.url ?? Shell.pageURL
        guard url.host == "localhost", url.path == "/PlateKineticsAnalysis.html", let data = load() else {
            let body = Data("not found".utf8)
            urlSchemeTask.didReceive(HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1",
                                                     headerFields: ["Content-Type": "text/plain", "Content-Length": String(body.count)])!)
            urlSchemeTask.didReceive(body)
            urlSchemeTask.didFinish()
            return
        }
        let headers = [
            "Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count), "Cache-Control": "no-store",
            "Content-Security-Policy": "script-src 'self' 'unsafe-inline' 'unsafe-eval' blob: data:; object-src 'none'",
        ]
        urlSchemeTask.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func load() -> Data? {
        if page == nil, let url = Bundle.main.url(forResource: "PlateKineticsAnalysis", withExtension: "html", subdirectory: "web") {
            page = try? Data(contentsOf: url)
        }
        return page
    }
}

/// The page's messages to the window (only those of the program's own page, in its main frame).
@MainActor final class MessageRelay: NSObject, WKScriptMessageHandler {
    weak var shell: Shell?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == Shell.scheme, let text = message.body as? String else { return }
        shell?.receive(text)
    }
}

/// A file handed to the page, as read on a background thread.
enum Incoming {
    case oldpk(name: String, path: String)
    case project(name: String, path: String, text: String, pkd: Bool)
    case experiment(name: String, path: String, run: String, info: String, analysis: String?, hashOk: Bool)
    case data(name: String, path: String, base64: String)
    case failed(path: String, en: String, zh: String)

    static let dataExtensions: Set<String> = ["pkd", "pkproj", "pka", "json", "xlsx", "xls", "csv", "tsv", "txt", "qps", "qpsx", "pcrd", "ruc"]
    static let maxData = 200 << 20

    /// The text of a JSON entry as the page is given it (a byte order mark taken off); nil when it is not one JSON object.
    static func objectText(_ data: Data) -> String? {
        var d = data
        if d.starts(with: [0xEF, 0xBB, 0xBF]) { d = d.dropFirst(3) }
        guard JSON.isObject(d), let text = String(data: d, encoding: .utf8) else { return nil }
        return text
    }

    static func read(_ url: URL) -> Incoming {
        let name = url.lastPathComponent, path = url.path, ext = url.pathExtension.lowercased()
        do {
            if ext == "pk" { return .oldpk(name: name, path: path) }
            let size = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.intValue ?? 0
            if ext == "pkd" {
                let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                let zip = try ZipReader(data)
                if let project = try PkFile.projectText(zip) { return .project(name: name, path: path, text: project, pkd: true) }
                let c = try PkFile.read(zip, all: false)
                guard let run = objectText(c.runBytes) else { throw PkProblem("run.json is not a JSON object", "run.json 不是 JSON 对象") }
                guard let info = objectText(Data(c.infoText.utf8)) else { throw PkProblem("info.json is not a JSON object", "info.json 不是 JSON 对象") }
                var analysis: String?
                if let a = c.analysisBytes {
                    if let text = objectText(a), let parsed = try? JSON.parse(Data(text.utf8)) {
                        try PkFile.checkAnalysisFormat(parsed)
                        analysis = text
                    } else { Log.warning("the saved analysis of " + path + " cannot be read: the run is shown without it") }
                }
                return .experiment(name: name, path: path, run: run, info: info, analysis: analysis, hashOk: PkFile.hashOk(c))
            }
            if ext == "pkproj" || ext == "pka" || ext == "json" {
                guard size <= PkFile.maxProjectPart else { throw PkProblem("the file is too large", "文件太大") }
                let text = try String(contentsOf: url, encoding: .utf8)
                return .project(name: name, path: path, text: text, pkd: false)
            }
            guard size <= maxData else { throw PkProblem("the file is too large (" + String(size >> 20) + " MB)", "文件太大（" + String(size >> 20) + " MB）") }
            return .data(name: name, path: path, base64: try Data(contentsOf: url).base64EncodedString())
        } catch let p as PkProblem {
            return .failed(path: path, en: p.description, zh: p.zh)
        } catch let z as ZipProblem {
            return .failed(path: path, en: "not a readable .pkd file: " + z.description, zh: "不是能读的 .pkd 文件：" + z.description)
        } catch {
            let (en, zh) = FileProblem.words(error)
            return .failed(path: path, en: en, zh: zh)
        }
    }
}

@MainActor
final class Shell: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    static let scheme = "pkapp"
    static let pageURL = URL(string: "pkapp://localhost/PlateKineticsAnalysis.html")!

    let window: NSWindow
    let webView: WKWebView
    let settings: ProgramSettings
    let grants = Grants()
    let printer = Printer()
    let updater = Updater()
    weak var automation: ShellAutomation?
    /// The page chose its language (the menus follow it); the recent files changed (the menu of them follows).
    var onLanguage: (() -> Void)?
    var onRecent: (() -> Void)?
    var lastRunUnclean = false

    private let server: PageServer
    private let relay: MessageRelay
    private let autosave: LatestFile
    private(set) var pageReady = false
    private(set) var left = false
    private var toOpen: [URL] = []
    private var openScheduled = false
    private var recentMax = 10
    private var zoom: Double = 1
    private var toldZoom: Double = -1
    private var lastExportFolder: URL?
    private var keepPrevious = true
    private var pendingUpdate: UpdateFound?
    private var installing = false
    private var lastPercent = -1
    private var checksStarted = false
    private var checkTimer: Timer?
    private var crashes: [Date] = []
    private var leaving = false
    private var leftPage: (() -> Void)?
    var quitForUpdate = false

    var autosaveURL: URL { AppInfo.dataFolder.appendingPathComponent("autosave.json") }
    var recentURL: URL { AppInfo.dataFolder.appendingPathComponent("recent.json") }

    init(settings: ProgramSettings) {
        self.settings = settings
        autosave = LatestFile(AppInfo.dataFolder.appendingPathComponent("autosave.json"))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = WKUserContentController()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let server = PageServer(), relay = MessageRelay()
        config.setURLSchemeHandler(server, forURLScheme: Shell.scheme)
        config.userContentController.add(relay, name: "pkhost")
        self.server = server
        self.relay = relay
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800), configuration: config)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(1500, screen.width * 0.94), height: min(950, screen.height * 0.94))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        relay.shell = self
        zoom = UserDefaults.standard.object(forKey: "zoom") as? Double ?? 1
        if !(0.5...3).contains(zoom) { zoom = 1 }
        window.title = AppInfo.name
        window.minSize = NSSize(width: 900, height: 560)
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentView = webView
        window.delegate = self
        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.setFrameAutosaveName("MainWindow")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false
        webView.pageZoom = CGFloat(zoom)
        loadRecentMax()
        watchSystemLook()
    }

    /// Shows the window with the page.
    func start() {
        Log.info("the window opens with the page")
        installBridge()
        webView.load(URLRequest(url: Shell.pageURL))
        window.makeKeyAndOrderFront(nil)
    }

    private func installBridge() {
        let content = webView.configuration.userContentController
        content.removeAllUserScripts()
        var source = ""
        if let url = Bundle.main.url(forResource: "bridge", withExtension: "js"), let text = try? String(contentsOf: url, encoding: .utf8) { source = text }
        else { Log.error("bridge.js is missing from the program: the page cannot reach its window") }
        source = source.replacingOccurrences(of: "__PKHOST_JSON__", with: JSON.write(hostInfo()))
        content.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    /// window.PKHost: where the page is shown, and what the window can do.
    func hostInfo() -> JValue {
        J(["window": true, "desktop": true, "standalone": true, "analysisOnly": true, "platform": "mac",
           "nativePdf": true, "updater": true, "autoUpdate": settings.autoCheck, "appName": AppInfo.appName, "program": AppInfo.name,
           "zoomTo": true, "zoom": zoom, "recentPins": true, "pdfPageSize": true, "saveStartIn": true, "downloadSaved": true,
           "clearCache": true, "titleBar": "system", "system": systemLook(), "version": AppInfo.version, "edition": "installed"])
    }

    // ---- to the page

    func post(_ message: JValue) {
        automation?.posted(message)
        guard !leaving else { return }
        webView.callAsyncJavaScript("return window.__pkShell ? window.__pkShell.deliver(text) : false", arguments: ["text": JSON.write(message)],
                                    in: nil, in: .page) { result in
            if case .failure(let error) = result { Log.warning("a message to the page was not taken (" + error.localizedDescription + ")") }
        }
    }

    // ---- from the page

    func receive(_ text: String) {
        guard let data = text.data(using: .utf8), let m = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cmd = m["cmd"] as? String else { return }
        // (after the event: a dialog must not be shown inside WebKit's call)
        Task { @MainActor in self.handle(cmd, m, data) }
    }

    private func handle(_ cmd: String, _ m: [String: Any], _ raw: Data) {
        func s(_ k: String) -> String? { m[k] as? String }
        func b(_ k: String) -> Bool { (m[k] as? Bool) ?? false }
        func n(_ k: String) -> Double? { (m[k] as? NSNumber)?.doubleValue }
        switch cmd {
        case "pageReady": pageReadyMessage()
        case "language":
            if let lang = s("lang"), lang == "zh" || lang == "en" { Lang.chinese = lang == "zh"; onLanguage?() }
        case "pickProjectFile": pickProjectFile()
        case "pickDataFiles": pickDataFiles()
        case "openRecent":
            let path = s("path")
            if let p = path, recentPaths().contains(where: { Grants.same($0, p) }) || grants.granted(p) { openRecent(p) }
            else if let p = path, !p.isEmpty {
                Log.warning("the page asked to open a file that is not among the recent files: not opened")
                tellOpenFailed(p, "This file is not among the recent files: open it with Open.", "这个文件不在最近打开的文件里，请用“打开”打开它。")
            }
        case "revealFile":
            if let p = s("path"), grants.granted(p) || recentPaths().contains(where: { Grants.same($0, p) }) { reveal(URL(fileURLWithPath: p)) }
        case "pinRecent", "removeRecent", "recentMax": changeRecent(cmd, s("path"), cmd == "recentMax" ? m["n"] : m["pinned"])
        case "clearRecent":
            saveRecent(loadRecent().filter { $0.pinned })
            tellRecent()
        case "saveProjectFile":
            keepPrevious = !(m["keepPrevious"] as? Bool == false)
            saveProjectFile(path: s("path"), suggested: s("suggestedName"), text: s("text"), base64: s("base64"), startIn: s("startIn"),
                            notInto: (m["notInto"] as? [Any])?.compactMap { $0 as? String })
        case "saveAnalysisTo":
            saveAnalysisTo(s("path"), (try? JSON.parse(raw))?["analysis"])
        case "saveExperimentAs":
            var given: Data?
            if (s("source") ?? "").isEmpty, let b64 = s("base64") { given = Data(base64Encoded: b64) }
            saveExperimentAs(source: s("source"), suggested: s("suggestedName"), analysis: (try? JSON.parse(raw))?["analysis"], startIn: s("startIn"), replyPath: nil, given: given)
        case "autosaveWrite": autosave.write(s("json"))
        case "exportPdf": exportPdf(s("html"), s("filename"), landscape: b("landscape"), paper: s("pageSize") == "Letter" ? "Letter" : "A4")
        case "printHtml": printHtml(s("html"))
        case "download": saveDownload(s("name") ?? "download", s("base64"), s("error"))
        case "zoom":
            let to = n("to"), delta = n("delta") ?? 0
            applyZoom(to ?? (b("reset") ? 1 : zoom + delta))
        case "toggleFullscreen": window.toggleFullScreen(nil)
        case "attention":
            let count = Int(exactly: max(0, min(9999, (n("count") ?? 0).rounded()))) ?? 0
            NSApp.dockTile.badgeLabel = s("level") != "none" && count > 0 ? String(count) : nil
        case "checkUpdate": checkUpdate(manual: b("manual"))
        case "installUpdate": installUpdate(s("version"))
        case "dismissUpdate": if let v = s("version") { settings.skip(v) }
        case "cancelUpdate": updater.cancel()
        case "setAutoUpdate":
            if let on = m["on"] as? Bool { settings.setAutoCheck(on); renewHost() }
        case "api": answerApi(m)
        case "openLogFolder":
            try? FileManager.default.createDirectory(at: AppInfo.logFolder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(AppInfo.logFolder)
        case "openSettingsFile": reveal(settings.file)
        case "packReport": packReport(preview: b("preview"))
        case "clearCache": clearCache()
        case "rollback":
            post(J(["cmd": "rolledBack", "ok": false, "cancelled": false, "error": "there is no version to go back to", "errorZh": "没有可以退回的版本"]))
        default: break
        }
    }

    private func pageReadyMessage() {
        Log.info("the page reached its window")
        pageReady = true
        tellRecent()
        toldZoom = -1
        tellZoom()
        autosave.complete(3)
        if toOpen.isEmpty, let text = try? String(contentsOf: autosaveURL, encoding: .utf8) {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty && t != "{}" { post(J(["cmd": "autosaveRestored", "json": text])) }
        }
        tellNewVersion()
        if lastRunUnclean {
            lastRunUnclean = false
            post(J(["cmd": "lastRunEnded", "unclean": true]))
        }
        if !toOpen.isEmpty { scheduleOpen() }
        startUpdateChecks()
    }

    // ---- opening files

    /// Files or folders to open (Finder, the Dock, Open, a recent file): once the page is there.
    func open(_ urls: [URL]) {
        toOpen.append(contentsOf: urls)
        if pageReady { scheduleOpen() }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    private func scheduleOpen() {
        guard !openScheduled else { return }
        openScheduled = true
        // (the page's own start is given a moment, as in the Windows program)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            self.openScheduled = false
            let urls = self.toOpen
            self.toOpen = []
            self.sendLocal(urls)
        }
    }

    private func sendLocal(_ urls: [URL]) {
        var files: [URL] = []
        for url in urls {
            var folder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) else { continue }
            if folder.boolValue {
                let inside = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                files += inside.filter { Incoming.dataExtensions.contains($0.pathExtension.lowercased()) }.sorted { $0.path < $1.path }
            } else { files.append(url) }
        }
        guard !files.isEmpty else { return }
        let chosen = files
        DispatchQueue.global(qos: .userInitiated).async {
            let read = chosen.map { Incoming.read($0) }
            Task { @MainActor in self.deliver(read) }
        }
    }

    private func deliver(_ items: [Incoming]) {
        var batch: [JValue] = []
        for item in items {
            switch item {
            case .oldpk(let name, let path):
                batch.append(J(["kind": "oldpk", "name": name, "path": path]))
            case .project(let name, let path, let text, let pkd):
                batch.append(J(["kind": "project", "name": name, "path": path, "text": text]))
                if pkd { grants.grantProject(path) } else { grants.grant(path) }
                rememberRecent(URL(fileURLWithPath: path))
            case .experiment(let name, let path, let run, let info, let analysis, let hashOk):
                if !hashOk {
                    Log.warning("the raw data of " + path + " do not have their checksum: they were changed after the run")
                    let r = ask("checksum", T("原始数据被改过", "The raw data were changed"),
                                T("这个文件里的原始数据在记录以后被改过（校验值对不上）：\n", "The raw data in this file were changed after the run (their checksum does not match):\n")
                                    + path + "\n\n" + T("仍然打开吗？", "Open it anyway?"),
                                [T("不打开", "Do Not Open"), T("仍然打开", "Open Anyway")], cancel: 0)
                    if r != 1 { continue }
                }
                grants.grantExperiment(path)
                batch.append(.object([("kind", .string("pk")), ("name", .string(name)), ("path", .string(path)), ("run", .raw(run)),
                                      ("analysis", analysis.map { JValue.raw($0) } ?? .null), ("info", .raw(info))]))
                rememberRecent(URL(fileURLWithPath: path))
            case .data(let name, let path, let base64):
                batch.append(J(["kind": "data", "name": name, "path": path, "dataBase64": base64]))
                rememberRecent(URL(fileURLWithPath: path))
            case .failed(let path, let en, let zh):
                Log.warning("could not read the file " + path + ": " + en)
                tellOpenFailed(path, en, zh)
            }
        }
        if !batch.isEmpty { post(.object([("cmd", .string("openLocalBatch")), ("files", .array(batch))])) }
    }

    private func tellOpenFailed(_ path: String, _ en: String, _ zh: String) {
        post(J(["cmd": "openRecentFailed", "path": path, "error": T(zh, en), "errorEn": en, "errorZh": zh]))
    }

    private func openRecent(_ path: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.isReadableFile(atPath: path) else {
            let (en, zh) = FileManager.default.fileExists(atPath: path)
                ? ("this file cannot be read (no permission)", "这个文件无法读取（没有权限）")
                : ("the file is not there any more (moved, renamed or deleted)", "这个文件已经不在了（被移动、改名或删除）")
            tellOpenFailed(path, en, zh)
            return
        }
        open([url])
    }

    func pickProjectFile() {
        let types = ["pkd", "pkproj", "pka", "json"].compactMap { UTType(filenameExtension: $0) }
        guard let urls = askOpen(purpose: "project", multiple: false, folders: false, types: types), !urls.isEmpty else { return }
        open(urls)
    }

    func pickDataFiles() {
        let types = Incoming.dataExtensions.sorted().compactMap { UTType(filenameExtension: $0) }
        guard let urls = askOpen(purpose: "data", multiple: true, folders: true, types: types), !urls.isEmpty else { return }
        open(urls)
    }

    // ---- recent files (recent.json: {"max", "items": [{"path", "pinned"}]}; pinned ones first, never dropped)

    struct Recent { var path: String; var pinned: Bool }

    private func loadRecentMax() {
        guard let data = try? Data(contentsOf: recentURL), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let max = o["max"] as? Int, (5...50).contains(max) else { return }
        recentMax = max
    }

    func loadRecent() -> [Recent] {
        guard let data = try? Data(contentsOf: recentURL), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let items = o["items"] as? [[String: Any]] else { return [] }
        var list: [Recent] = []
        for item in items {
            guard let p = item["path"] as? String, !p.isEmpty, !list.contains(where: { Grants.same($0.path, p) }) else { continue }
            list.append(Recent(path: p, pinned: item["pinned"] as? Bool ?? false))
        }
        return list.filter { $0.pinned } + list.filter { !$0.pinned }
    }

    func recentPaths() -> [String] { loadRecent().map { $0.path } }

    private func saveRecent(_ list: [Recent]) {
        let pinned = list.filter { $0.pinned }
        let kept = pinned + list.filter { !$0.pinned }.prefix(max(0, recentMax - pinned.count))
        let file: [String: Any] = ["max": recentMax, "items": kept.map { ["path": $0.path, "pinned": $0.pinned] as [String: Any] }]
        do {
            try FileManager.default.createDirectory(at: AppInfo.dataFolder, withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted]).write(to: recentURL, options: .atomic)
        } catch { Log.warning("the list of recent files could not be written (" + error.localizedDescription + ")") }
        onRecent?()
    }

    func tellRecent() {
        let items: [JValue] = loadRecent().map { r in
            J(["name": URL(fileURLWithPath: r.path).lastPathComponent, "path": r.path, "exists": FileManager.default.fileExists(atPath: r.path), "pinned": r.pinned])
        }
        post(.object([("cmd", .string("recentFiles")), ("items", .array(items)), ("max", JValue.num(Double(recentMax)))]))
    }

    func rememberRecent(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard FileManager.default.fileExists(atPath: path) else { return }
        var list = loadRecent()
        let pinned = list.contains { Grants.same($0.path, path) && $0.pinned }
        list.removeAll { Grants.same($0.path, path) }
        list.insert(Recent(path: path, pinned: pinned), at: pinned ? 0 : list.filter { $0.pinned }.count)
        saveRecent(list)
        tellRecent()
    }

    private func changeRecent(_ cmd: String, _ path: String?, _ value: Any?) {
        var list = loadRecent()
        if cmd == "recentMax" {
            guard let n = (value as? NSNumber)?.intValue else { return }
            recentMax = max(5, min(50, n))
        } else {
            guard let at = list.firstIndex(where: { Grants.same($0.path, path) }) else { return }
            if cmd == "pinRecent" { list[at].pinned = value as? Bool ?? false } else { list.remove(at: at) }
        }
        saveRecent(list.filter { $0.pinned } + list.filter { !$0.pinned })
        tellRecent()
    }

    func clearRecent() {
        saveRecent(loadRecent().filter { $0.pinned })
        tellRecent()
    }

    private func reveal(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        else { NSWorkspace.shared.open(url.deletingLastPathComponent()) }
    }

    // ---- saving

    private static var pkdType: UTType { UTType("com.synsaa.pkd") ?? UTType(filenameExtension: "pkd") ?? .data }

    private func startFolder(_ startIn: String?) -> URL? {
        let fm = FileManager.default
        switch startIn {
        case "documents": return fm.urls(for: .documentDirectory, in: .userDomainMask).first
        case "desktop": return fm.urls(for: .desktopDirectory, in: .userDomainMask).first
        case "downloads": return fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
        default: return nil
        }
    }

    enum Changed { case overwrite, saveAs, cancel }

    /// The file was changed by someone else since this window read or wrote it: Save as (the default), Overwrite, Cancel.
    private func askChanged(_ url: URL, keepsBak: Bool = true) -> Changed {
        let text = T("这个文件在打开以后被别的程序或别人改过：\n", "This file was changed by another program or person after it was opened here:\n") + url.path + "\n\n"
            + (keepsBak ? T("覆盖：别人的改动会丢掉，上一版留在同名的隐藏 .bak 文件里。", "Overwrite: the other changes are lost; the version before stays as a hidden .bak file.")
                        : T("覆盖：别人的改动会丢掉；不留上一版（“保留上一版”已关闭）。", "Overwrite: the other changes are lost; no copy is kept (\"Keep the version before\" is off)."))
        switch ask("changed", T("文件被别处改过", "The file was changed elsewhere"), text, [T("另存为…", "Save As…"), T("覆盖", "Overwrite"), T("取消", "Cancel")], cancel: 2) {
        case 0: return .saveAs
        case 1: return .overwrite
        default: return .cancel
        }
    }

    /// "Save" of the project: written without a dialog only into a project file this window handed out; else the user
    /// chooses the place. notInto: files never written (a copy of a dataset never takes the place of an open project).
    func saveProjectFile(path: String?, suggested: String?, text: String?, base64: String?, startIn: String?, notInto: [String]?) {
        func answer(_ fields: KeyValuePairs<String, Any?>) {
            var items: [(String, JValue)] = [("cmd", .string("projectSaved"))]
            for f in fields { items.append((f.key, JValue.from(f.value))) }
            post(.object(items))
        }
        let bytes: Data? = base64 != nil ? Data(base64Encoded: base64!) : text.map { Data($0.utf8) }
        guard let data = bytes else { answer(["ok": false, "error": T("没有要保存的内容", "nothing to save")]); return }
        if let big = Shell.tooLarge(data) { answer(["ok": false, "error": T(big.1, big.0)]); return }
        var name = suggested.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "project.pkd"
        var target: URL? = grants.mayWrite(path) ? URL(fileURLWithPath: path!) : nil
        if let t = target, grants.changedSince(t.path) {
            switch askChanged(t, keepsBak: keepPrevious) {
            case .cancel: answer(["ok": false, "cancelled": true]); return
            case .saveAs: name = t.lastPathComponent; target = nil
            case .overwrite: break
            }
        }
        if target == nil {
            if let p = path, !p.isEmpty { Log.warning("the page asked to save into a file this window did not hand out: the place is asked for") }
            // a recent file this window did not hand out in this session: the dialog opens on it
            var folder = startFolder(startIn) ?? lastExportFolder
            if let p = path, !p.isEmpty, !grants.mayWrite(p), recentPaths().contains(where: { Grants.same($0, p) }) {
                name = URL(fileURLWithPath: p).lastPathComponent
                folder = URL(fileURLWithPath: p).deletingLastPathComponent()
            }
            if !name.lowercased().hasSuffix(".pkd") { name = (name as NSString).deletingPathExtension + ".pkd" }
            guard let chosen = askSave(purpose: "project", suggested: name, type: Shell.pkdType, folder: folder) else {
                answer(["ok": false, "cancelled": true]); return
            }
            target = chosen
        }
        let full = target!.standardizedFileURL
        if let not = notInto, not.contains(where: { Grants.same($0, full.path) }) {
            answer(["ok": false, "error": T("这是一个已打开项目的文件，请给副本换一个名字", "That is the file of a project that is open: choose another name for the copy")])
            return
        }
        if FileManager.default.fileExists(atPath: full.path) && PkFile.isExperiment(full) {
            answer(["ok": false, "error": T("这是实验文件（原始数据），不能用项目覆盖它，请换一个名字", "That is an experiment file (measured data): a project cannot replace it - choose another name")])
            return
        }
        do {
            try SafeFile.write(full, data, keepBackup: keepPrevious)
            if !keepPrevious { try? FileManager.default.removeItem(atPath: full.path + SafeFile.backupSuffix) }
            grants.grantProject(full.path)
            lastExportFolder = full.deletingLastPathComponent()
            rememberRecent(full)
            Log.info("a project was saved: " + full.path)
            answer(["ok": true, "path": full.path, "name": full.lastPathComponent])
        } catch {
            let (en, zh) = Shell.words(error)
            Log.warning("a project file could not be saved (" + en + ")")
            answer(["ok": false, "error": T(zh, en), "errorEn": en, "errorZh": zh])
        }
    }

    /// The analysis into an experiment file this window opened: raw data copied byte for byte, the file before kept as
    /// a hidden .bak.
    func saveAnalysisTo(_ path: String?, _ analysis: JValue?) {
        var error: String?, savedAt: String?
        if let path = path, !path.isEmpty, let analysis = analysis {
            let url = URL(fileURLWithPath: path)
            if url.pathExtension.lowercased() != "pkd" || !FileManager.default.fileExists(atPath: path) {
                error = T("不是一个 .pkd 文件", "not a .pkd file")
            } else if !grants.mayWriteAnalysis(path) {
                Log.warning("the page asked to save an analysis into a file this window did not open: not saved")
                error = T("这不是本窗口打开的实验文件", "not an experiment file this window opened")
            } else {
                if grants.changedSince(path) {
                    switch askChanged(url) {
                    case .saveAs:
                        saveExperimentAs(source: path, suggested: url.lastPathComponent, analysis: analysis, startIn: nil, replyPath: path, given: nil)
                        return
                    case .cancel:
                        post(J(["cmd": "analysisSaved", "path": path, "ok": false, "cancelled": true]))
                        return
                    case .overwrite: break
                    }
                }
                do {
                    let c = try PkFile.read(ZipReader(Data(contentsOf: url)), all: true)
                    let kept = try PkFile.normalized(analysis, savedBy: AppInfo.userOnMachine())
                    try SafeFile.write(url, PkFile.withAnalysis(c, kept), validate: PkFile.validate, keepBackup: true)
                    grants.stamp(path)
                    savedAt = kept["savedAt"]?.string
                    Log.info("the analysis was saved into " + path)
                } catch let e { let (en, zh) = Shell.words(e); error = T(zh, en); Log.warning("the analysis could not be saved into " + path + " (" + en + ")") }
            }
        } else { error = T("没有文件或没有分析", "no file or no analysis") }
        post(J(["cmd": "analysisSaved", "path": path, "ok": error == nil, "savedAt": savedAt, "error": error]))
    }

    /// "Save as…" of an experiment: asks where, and writes the experiment at source there with the page's analysis
    /// (given: the file as the page holds it, for one whose place the window does not know).
    func saveExperimentAs(source: String?, suggested: String?, analysis: JValue?, startIn: String?, replyPath: String?, given: Data?) {
        var error: String?, savedAt: String?, target: URL?
        let src = (source ?? "").isEmpty ? nil : source
        if let analysis = analysis, given != nil || (src != nil && FileManager.default.fileExists(atPath: src!)) {
            var name = suggested.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "experiment.pkd"
            if !name.lowercased().hasSuffix(".pkd") { name += ".pkd" }
            let folder = startFolder(startIn) ?? lastExportFolder ?? src.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
            guard let chosen = askSave(purpose: "experiment", suggested: name, type: Shell.pkdType, folder: folder) else {
                post(J(["cmd": "analysisSaved", "ok": false, "cancelled": true, "path": replyPath ?? source]))
                return
            }
            target = chosen
            do {
                let data = try given ?? Data(contentsOf: URL(fileURLWithPath: src!))
                let c = try PkFile.read(ZipReader(data), all: true)
                let kept = try PkFile.normalized(analysis, savedBy: AppInfo.userOnMachine())
                try SafeFile.write(chosen, PkFile.withAnalysis(c, kept), validate: PkFile.validate, keepBackup: FileManager.default.fileExists(atPath: chosen.path))
                grants.grantExperiment(chosen.path)
                savedAt = kept["savedAt"]?.string
                lastExportFolder = chosen.deletingLastPathComponent()
                rememberRecent(chosen)
                Log.info("the experiment was saved with its analysis as " + chosen.path)
            } catch let e { let (en, zh) = Shell.words(e); error = T(zh, en); Log.warning("the experiment could not be saved as a new file (" + en + ")") }
        } else { error = T("没有实验文件或没有分析", "no experiment file or no analysis") }
        post(J(["cmd": "analysisSaved", "path": replyPath ?? target?.path ?? source, "savedTo": error == nil ? target?.path : nil,
                "name": target?.lastPathComponent, "ok": error == nil, "savedAt": savedAt, "error": error]))
    }

    /// Why a project's bytes are too large for the page to open again ((English, Chinese)); nil when they are not.
    static func tooLarge(_ data: Data) -> (String, String)? {
        var largest = data.count
        if data.starts(with: [0x50, 0x4B]), let zip = try? ZipReader(data) { largest = zip.entries.map { $0.size }.max() ?? 0 }
        guard largest > PkFile.maxProjectPart else { return nil }
        let mb = String(largest >> 20)
        return ("the project is too large (" + mb + " MB; at most 256 MB): saved, it could not be opened again. Save its datasets in several files.",
                "项目太大（" + mb + " MB，最多 256 MB）：存下来以后就打不开了。请把数据集分开存成几个文件。")
    }

    /// An error in words for the page: (English, Chinese).
    static func words(_ error: Error) -> (String, String) {
        if let p = error as? PkProblem { return (p.description, p.zh) }
        if let z = error as? ZipProblem { return ("the file is not a readable .pkd file: " + z.description, "文件不是能读的 .pkd 文件：" + z.description) }
        if let j = error as? JSONProblem { return (j.description, j.description) }
        return FileProblem.words(error)
    }

    // ---- downloads, PDF, print

    private func saveDownload(_ name: String, _ base64: String?, _ failure: String?) {
        let suggested = URL(fileURLWithPath: name).lastPathComponent
        guard failure == nil, let b64 = base64, let data = Data(base64Encoded: b64) else {
            Log.warning("a download of the page could not be read (" + (failure ?? "no data") + ")")
            post(J(["cmd": "downloadSaved", "name": suggested, "suggested": suggested, "ok": false]))
            return
        }
        let ext = URL(fileURLWithPath: suggested).pathExtension
        let type = ext.isEmpty ? nil : UTType(filenameExtension: ext)
        let folder = lastExportFolder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard let target = askSave(purpose: "download", suggested: suggested, type: type, folder: folder) else {
            post(J(["cmd": "downloadSaved", "name": suggested, "suggested": suggested, "ok": false]))
            return
        }
        do {
            try data.write(to: target, options: .atomic)
            lastExportFolder = target.deletingLastPathComponent()
            Log.info("a download is saved as " + target.path)
            post(J(["cmd": "downloadSaved", "name": target.lastPathComponent, "suggested": suggested, "ok": true]))
        } catch {
            let (en, zh) = FileProblem.words(error)
            post(J(["cmd": "downloadSaved", "name": suggested, "suggested": suggested, "ok": false]))
            _ = ask("download", T("没能保存", "Not saved"), T(zh, en), [T("好", "OK")], cancel: nil)
        }
    }

    private func exportPdf(_ html: String?, _ filename: String?, landscape: Bool, paper: String) {
        guard let html = html, !html.isEmpty else {
            post(J(["cmd": "pdfExported", "ok": false, "error": "PDF engine unavailable"]))
            return
        }
        var name = URL(fileURLWithPath: filename ?? "report.pdf").lastPathComponent
        if !name.lowercased().hasSuffix(".pdf") { name += ".pdf" }
        guard let target = askSave(purpose: "pdf", suggested: name, type: .pdf, folder: lastExportFolder) else {
            post(J(["cmd": "pdfExported", "ok": false, "cancelled": true]))
            return
        }
        lastExportFolder = target.deletingLastPathComponent()
        printer.run(html: html, to: target, paper: paper, landscape: landscape, parent: window) { [weak self] ok, error in
            self?.post(J(["cmd": "pdfExported", "ok": ok, "path": target.path, "name": target.lastPathComponent, "error": ok ? "" : (error ?? "")]))
            if ok { Log.info("a PDF was exported to " + target.path) } else { Log.warning("the PDF export failed (" + (error ?? "") + ")") }
        }
    }

    private func printHtml(_ html: String?) {
        guard let html = html, !html.isEmpty else { return }
        let (paper, landscape) = Printer.paper(of: html)
        let target = automation?.printTarget()
        printer.run(html: html, to: target, paper: paper, landscape: landscape, parent: window) { [weak self] ok, error in
            if let error = error, !ok { _ = self?.ask("print", T("没能打印", "Not printed"), error, [T("好", "OK")], cancel: nil) }
        }
    }

    // ---- zoom, full screen, the look of the system

    func applyZoom(_ factor: Double) {
        zoom = max(0.5, min(3, (factor * 100).rounded() / 100))
        webView.pageZoom = CGFloat(zoom)
        UserDefaults.standard.set(zoom, forKey: "zoom")
        tellZoom()
    }

    private func tellZoom() {
        guard pageReady, abs(toldZoom - zoom) > 0.001 else { return }
        toldZoom = zoom
        post(J(["cmd": "zoomChanged", "zoom": zoom]))
    }

    func windowDidEnterFullScreen(_ notification: Notification) { if pageReady { post(J(["cmd": "fullscreenChanged", "on": true])) } }
    func windowDidExitFullScreen(_ notification: Notification) { if pageReady { post(J(["cmd": "fullscreenChanged", "on": false])) } }

    /// The accent colour, more contrast, fewer animations, the dark look ({accent, textScale, highContrast, animations,
    /// darkApps}, as the Windows program gives them).
    func systemLook() -> JValue {
        var accent: Any?
        if let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) {
            accent = String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }
        let ws = NSWorkspace.shared
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return J(["accent": accent, "textScale": 1, "highContrast": ws.accessibilityDisplayShouldIncreaseContrast,
                  "animations": !ws.accessibilityDisplayShouldReduceMotion, "darkApps": dark])
    }

    private var appearanceWatch: NSKeyValueObservation?

    private func watchSystemLook() {
        let tell: @MainActor () -> Void = { [weak self] in
            guard let self = self, self.pageReady else { return }
            if case .object(var items) = self.systemLook() { items.insert(("cmd", .string("systemLook")), at: 0); self.post(.object(items)) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in tell() }
        }
        NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in tell() }
        }
        appearanceWatch = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
            Task { @MainActor in tell() }
        }
    }

    // ---- updates

    private func updateInfo(_ f: UpdateFound?, manual: Bool, state: String? = nil, progress: Int? = nil,
                            error: (String, String)? = nil, cancelled: Bool = false, lastCheck: String? = nil) -> JValue {
        let found = f ?? UpdateFound()
        let canInstall = found.available && found.assetURL != nil && found.sha256 != nil && Updater.cannotReplace() == nil
        var items: [(String, JValue)] = [
            ("cmd", .string("updateInfo")), ("available", .bool(found.available)), ("manual", .bool(manual)), ("version", .string(found.version)),
            ("notes", .string(found.notes)), ("url", .string(found.url)), ("canInstall", .bool(canInstall)), ("auto", .bool(settings.autoCheck)),
        ]
        let en = error?.0 ?? found.errorEn, zh = error?.1 ?? found.errorZh
        if let en = en { items.append(("error", .string(en))) }
        if let zh = zh { items.append(("errorZh", .string(zh))) }
        if let state = state { items.append(("state", .string(state))) }
        if let progress = progress { items.append(("progress", JValue.num(Double(progress)))) }
        if cancelled { items.append(("cancelled", .bool(true))) }
        if let lastCheck = lastCheck { items.append(("lastCheck", .string(lastCheck))) }
        return .object(items)
    }

    /// The checks by themselves: 6 s after the page is there, then every hour, when the settings say one is due.
    private func startUpdateChecks() {
        guard !checksStarted else { return }
        checksStarted = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if self.settings.checkDue() { self.checkUpdate(manual: false) }
            self.checkTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
                Task { @MainActor in if let s = self, s.settings.checkDue() { s.checkUpdate(manual: false) } }
            }
        }
    }

    func checkUpdate(manual: Bool) {
        if settings.offline {
            if manual { post(updateInfo(nil, manual: true, error: ("Offline: the program sends no network request (Settings → Network)", "离线：程序不发送任何网络请求（设置 → 网络）"))) }
            return
        }
        updater.check(beta: settings.channel == "beta", skipped: settings.skipped, manual: manual) { found in
            Task { @MainActor in
                let now = Date()
                self.settings.recordCheck(now)
                if found.errorEn == nil { self.pendingUpdate = found } else { Log.warning("the check for updates failed (" + (found.errorEn ?? "") + ")") }
                if found.available { Log.info("version " + found.version + " is available") }
                self.post(self.updateInfo(found, manual: manual, lastCheck: Clock.iso(now)))
            }
        }
    }

    /// "Update now": what this window's own check found, and only that.
    func installUpdate(_ version: String?) {
        guard !installing else { return }
        guard let f = pendingUpdate, f.available, f.version == version, let asset = f.assetURL, let sha = f.sha256 else {
            var shown = pendingUpdate ?? UpdateFound()
            if shown.version.isEmpty { shown.version = String((version ?? "").prefix(40)) }
            post(updateInfo(shown, manual: false, state: "error", error: ("this update was not found by the program's own check: check again", "程序自己的检查没有找到这个更新：请重新检查")))
            return
        }
        if let why = Updater.cannotReplace() { post(updateInfo(f, manual: false, state: "error", error: why)); return }
        installing = true
        lastPercent = -1
        post(updateInfo(f, manual: false, state: "downloading", progress: 0))
        updater.fetch(asset, progress: { percent in
            Task { @MainActor in
                guard percent != self.lastPercent else { return }
                self.lastPercent = percent
                self.post(self.updateInfo(f, manual: false, state: "downloading", progress: percent))
            }
        }, done: { file, error in
            Task { @MainActor in
                guard let file = file else {
                    self.installing = false
                    let cancelled = (error as NSError?)?.code == NSURLErrorCancelled
                    let (en, zh) = error.map { Shell.words($0) } ?? ("the download failed", "下载失败")
                    Log.warning("the update to version " + f.version + (cancelled ? " was cancelled" : " failed: " + en))
                    self.post(self.updateInfo(f, manual: false, state: "error", error: (en, zh), cancelled: cancelled))
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let app = try Updater.unpack(file, sha256: sha, version: f.version)
                        Task { @MainActor in self.finishInstall(app, f) }
                    } catch {
                        Task { @MainActor in
                            self.installing = false
                            let (en, zh) = Shell.words(error)
                            Log.warning("the update to version " + f.version + " failed: " + en)
                            self.post(self.updateInfo(f, manual: false, state: "error", error: (en, zh)))
                        }
                    }
                }
            }
        })
    }

    private func finishInstall(_ app: URL, _ f: UpdateFound) {
        post(updateInfo(f, manual: false, state: "installing"))
        do {
            let placed = try Updater.replace(with: app)
            Log.info("updated to version " + f.version + ": the program starts again")
            Updater.relaunch(placed)
            quitForUpdate = true
            NSApp.terminate(nil)
        } catch {
            installing = false
            let (en, zh) = Shell.words(error)
            Log.warning("the update could not take the place of this program: " + en)
            post(updateInfo(f, manual: false, state: "error", error: (en, zh)))
        }
    }

    /// The first start of this version: the page shows what changed ({cmd: "updatedTo"}).
    private func tellNewVersion() {
        let mark = AppInfo.dataFolder.appendingPathComponent("seen-version.txt")
        let now = AppInfo.version
        let before = (try? String(contentsOf: mark, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard before != now else { return }
        try? FileManager.default.createDirectory(at: AppInfo.dataFolder, withIntermediateDirectories: true)
        try? now.write(to: mark, atomically: true, encoding: .utf8)
        if let b = before, Updater.compare(now, b) > 0 { post(J(["cmd": "updatedTo", "from": b, "to": now])) }
    }

    private func renewHost() {
        installBridge()           // (a page loaded again reads it)
        webView.evaluateJavaScript("window.__pkShell && window.__pkShell.setHost(" + JSON.write(J(["autoUpdate": settings.autoCheck])) + ")", completionHandler: nil)
    }

    // ---- the program's settings, the report for support, the cache

    private func answerApi(_ m: [String: Any]) {
        let method = ((m["method"] as? String) ?? "GET").uppercased()
        let (status, body) = settings.answer(method: method, path: (m["path"] as? String) ?? "", body: m["body"])
        post(.object([("cmd", .string("apiResult")), ("id", JValue.from(m["id"])), ("status", JValue.num(Double(status))), ("body", body)]))
    }

    private func packReport(preview: Bool) {
        var files: [(String, URL)] = []
        let fm = FileManager.default
        for name in ["analysis.log", "analysis.log.1"] {
            let url = AppInfo.logFolder.appendingPathComponent(name)
            if fm.fileExists(atPath: url.path) { files.append(("logs/" + name, url)) }
        }
        if fm.fileExists(atPath: settings.file.path) { files.append(("settings.json", settings.file)) }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var arch = "unknown"
        #if arch(arm64)
        arch = "Apple chip (arm64)"
        #elseif arch(x86_64)
        arch = "Intel (x86_64)"
        #endif
        let language: String = Locale.preferredLanguages.first ?? "?"
        let versions = "\(AppInfo.name) \(AppInfo.version) (macOS program)\nmacOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion), \(arch)\nlanguage \(language), zoom \(zoom)\n"
        if preview {
            let names: [JValue] = files.map { .string($0.0) } + [.string("versions.txt")]
            post(.object([("cmd", .string("reportPreview")), ("files", .array(names)),
                          ("note", .string("the user's home folder is cut from the paths; no experiment in it")), ("noteZh", .string("路径里的用户文件夹会去掉，里面没有实验数据"))]))
            return
        }
        do {
            var zip = ZipWriter()
            let home = NSHomeDirectory()
            for (name, url) in files {
                var data = try Data(contentsOf: url)
                if let text = String(data: data, encoding: .utf8) { data = Data(text.replacingOccurrences(of: home, with: "~").utf8) }
                zip.add(name, data)
            }
            zip.add("versions.txt", Data(versions.utf8))
            let stamp = Clock.now().prefix(16).replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "T", with: " ")
            let desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask).first ?? AppInfo.dataFolder
            let target = desktop.appendingPathComponent(AppInfo.name + " report " + stamp + ".zip")
            try zip.finish().write(to: target, options: .atomic)
            post(J(["cmd": "reportPacked", "ok": true, "path": target.path, "name": target.lastPathComponent]))
            if automation == nil { NSWorkspace.shared.activateFileViewerSelecting([target]) }
        } catch {
            let (en, zh) = FileProblem.words(error)
            post(J(["cmd": "reportPacked", "ok": false, "error": en, "errorZh": "问题报告没能打包（" + zh + "）"]))
        }
    }

    private func clearCache() {
        let kinds: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache]
        WKWebsiteDataStore.default().removeData(ofTypes: kinds, modifiedSince: Date(timeIntervalSince1970: 0)) { [weak self] in
            Task { @MainActor in self?.post(J(["cmd": "cacheCleared", "ok": true])) }
        }
        Log.info("the web view's caches were cleared (asked by the page)")
    }

    // ---- dialogs (the self-test answers them itself)

    /// A question with buttons; the index of the button chosen. cancel: the button Esc presses.
    func ask(_ purpose: String, _ title: String, _ text: String, _ buttons: [String], cancel: Int?) -> Int {
        if let a = automation { return a.answer(purpose: purpose, buttons: buttons) }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = .warning
        for (k, title) in buttons.enumerated() {
            let button = alert.addButton(withTitle: title)
            if k == cancel && k != 0 { button.keyEquivalent = "\u{1b}" }
        }
        let r = alert.runModal()
        return r.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    private func askSave(purpose: String, suggested: String, type: UTType?, folder: URL?) -> URL? {
        if let a = automation { return a.savePath(purpose: purpose, suggested: suggested) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggested
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        if let type = type { panel.allowedContentTypes = [type]; panel.allowsOtherFileTypes = true }
        if let folder = folder, FileManager.default.fileExists(atPath: folder.path) { panel.directoryURL = folder }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func askOpen(purpose: String, multiple: Bool, folders: Bool, types: [UTType]) -> [URL]? {
        if let a = automation { return a.openPaths(purpose: purpose) }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = multiple
        panel.canChooseFiles = true
        panel.canChooseDirectories = folders
        if !types.isEmpty { panel.allowedContentTypes = types }
        if let folder = lastExportFolder { panel.directoryURL = folder }
        return panel.runModal() == .OK ? panel.urls : nil
    }

    // ---- links that leave the program: only web and mail addresses, to the system

    func openExternally(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        guard (scheme == "http" || scheme == "https") && !(url.host ?? "").isEmpty || scheme == "mailto" else {
            Log.warning("a link of the page was not opened (only http, https and mailto addresses are handed to the system)")
            return
        }
        if let a = automation { a.external(url); return }
        NSWorkspace.shared.open(url)
    }

    // ---- the web view

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        let scheme = url.scheme?.lowercased() ?? ""
        let main = navigationAction.targetFrame?.isMainFrame ?? true
        if scheme == Shell.scheme || scheme == "about" || (!main && (scheme == "blob" || scheme == "data")) {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        // the page must not wander off to another site inside the program's window
        openExternally(url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Log.detail("loaded: " + (webView.url?.absoluteString ?? "?"))
        if webView.url?.absoluteString == "about:blank", let f = leftPage { leftPage = nil; f() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if leaving, let f = leftPage { leftPage = nil; f(); return }
        Log.warning("the page could not be loaded (" + error.localizedDescription + ")")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Log.warning("the web view's process ended: the page is loaded again")
        guard !leaving else { return }
        crashes = crashes.filter { Date().timeIntervalSince($0) < 600 } + [Date()]
        guard crashes.count <= 5 else { Log.error("the web view failed 5 times in 10 minutes; it is not loaded again"); return }
        pageReady = false
        webView.load(URLRequest(url: Shell.pageURL))
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { openExternally(url) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        _ = ask("alert", AppInfo.name, message, [T("好", "OK")], cancel: nil)
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(ask("confirm", AppInfo.name, message, [T("好", "OK"), T("取消", "Cancel")], cancel: 1) == 0)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if let a = automation { completionHandler(a.answer(purpose: "prompt", buttons: []) == 0 ? defaultText : nil); return }
        let alert = NSAlert()
        alert.messageText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: T("好", "OK"))
        alert.addButton(withTitle: T("取消", "Cancel")).keyEquivalent = "\u{1b}"
        completionHandler(alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        if let a = automation { completionHandler(a.openPaths(purpose: "input")); return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.beginSheetModal(for: window) { r in completionHandler(r == .OK ? panel.urls : nil) }
    }

    // ---- closing

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.terminate(nil)       // (one window: closing it ends the program, after the page was asked)
        return false
    }

    /// Before the program ends: the page is asked whether it holds unsaved work (then the user is asked), then left, so
    /// that its last copy of the session is written; done(true) when the program may end.
    func leave(_ done: @escaping (Bool) -> Void) {
        if left { done(true); return }
        guard !leaving else { return }
        guard pageReady, !quitForUpdate else { finishLeaving(done); return }
        webView.evaluateJavaScript("window.__pkShell ? window.__pkShell.unsaved() : false") { [weak self] result, _ in
            Task { @MainActor in
                guard let self = self else { done(true); return }
                if (result as? Bool) == true {
                    let r = self.ask("leave", T("有未保存的更改", "Some changes are not saved"),
                                     T("有些数据集的更改还没有存进文件。仍然退出吗？", "Some datasets have changes that are in no file yet. Quit anyway?"),
                                     [T("取消", "Cancel"), T("仍然退出", "Quit Anyway")], cancel: 0)
                    if r != 1 { done(false); return }
                }
                self.finishLeaving(done)
            }
        }
    }

    private func finishLeaving(_ done: @escaping (Bool) -> Void) {
        leaving = true
        var finished = false
        let end: () -> Void = { [weak self] in
            guard !finished else { return }
            finished = true
            self?.autosave.complete(3)
            self?.left = true
            done(true)
        }
        leftPage = end
        // the page goes (its "pagehide" writes the last copy of the session), then the copy is on the disk
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            end()
        }
    }

    /// The copy of the session on the disk now (the program ends).
    func flush() { autosave.complete(3) }
}

