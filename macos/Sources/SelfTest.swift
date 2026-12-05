// The program tests itself on a Mac without anybody at it (GitHub's Mac machines run it after every build):
//   PlateKineticsAnalysis --self-test=<folder> --phase=1   then   --phase=2   (a second start)
// It uses only made-up data (an example run it makes itself), answers the dialogs itself (Save as: a file in
// <folder>/work, questions: fixed answers), and writes what it saw: results.txt and results.json (every check, passed
// or failed), messages.txt (what the window told the page), screenshots (*.png) and the PDFs it made. Exit code 0: every
// check passed; 1: one failed; 3: it did not finish in time.
// Phase 1: the page loads and reaches its window; storage and crypto work; an experiment file opens as a double-click
// opens it; Save writes the analysis into it (the measured data byte for byte, the file before kept as .bak); a file the
// window did not hand out is not written; Save as, a project, a download, PDFs (A4 portrait, Letter landscape), printing,
// a link to a web site (to the system, not in the window), zoom, the program's settings, the check for updates; a file
// whose measured data were changed is not opened without asking; About, the settings and the Chinese page are shot.
// Phase 2: what the page kept (its storage) and what the window kept (recent files, the copy of the session) are back.
import AppKit
import WebKit
import PDFKit

/// The step the self-test is at (read by its watchdog on another thread).
var selfTestStep = "starting"

@MainActor
final class SelfTest: ShellAutomation {
    let out: URL
    let phase: Int
    let work: URL
    weak var shell: Shell?
    var app: AppDelegate?
    private var messages: [JValue] = []
    private var results: [(String, String, String)] = []         // (PASS | FAIL | INFO, what, detail)
    private var external: [String] = []
    private var nextSaveName: String?
    private var saveDialogs = 0
    private var dialogs: [String] = []

    init(out: URL, phase: Int) {
        self.out = out
        self.phase = phase
        work = out.appendingPathComponent("work", isDirectory: true)
    }

    // ---- the dialogs and what the window tells the page

    func savePath(purpose: String, suggested: String) -> URL? {
        saveDialogs += 1
        let name = nextSaveName ?? suggested
        nextSaveName = nil
        return work.appendingPathComponent(name)
    }
    func openPaths(purpose: String) -> [URL]? { nil }
    func answer(purpose: String, buttons: [String]) -> Int {
        dialogs.append(purpose)
        switch purpose {
        case "leave": return 1           // Quit anyway
        case "changed": return 1         // Overwrite
        case "checksum": return 0        // Do not open
        default: return 0
        }
    }
    func posted(_ message: JValue) { messages.append(message) }
    func printTarget() -> URL? { out.appendingPathComponent("print.pdf") }
    func external(_ url: URL) { external.append(url.absoluteString) }

    // ---- running

    private var watchdog: DispatchSourceTimer?

    func begin(_ shell: Shell) {
        self.shell = shell
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        say("phase " + String(phase) + ": the window is made")
        Timer.scheduledTimer(withTimeInterval: 420, repeats: false) { _ in
            Task { @MainActor in
                self.check("the self-test finished in time", false, "stopped after 7 minutes, at: " + selfTestStep)
                self.write()
                exit(3)
            }
        }
        // (a second watchdog on a thread of its own: it ends the test also when the main thread is stuck)
        let results = out.appendingPathComponent("results-phase" + String(phase) + ".txt")
        let dog = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
        dog.schedule(deadline: .now() + 450)
        dog.setEventHandler {
            let text = "FAIL  the self-test finished in time  [the main thread did not answer for 450 s; the last step: " + selfTestStep + "]\n"
            FileHandle.standardError.write(Data(text.utf8))
            if let old = try? String(contentsOf: results, encoding: .utf8) { try? (old + text).write(to: results, atomically: true, encoding: .utf8) }
            else { try? text.write(to: results, atomically: true, encoding: .utf8) }
            exit(3)
        }
        dog.resume()
        watchdog = dog
        Task { @MainActor in await self.run() }
    }

    /// What the test does now: printed (GitHub's machine keeps it) and kept for the watchdogs.
    private func say(_ text: String) {
        selfTestStep = text
        FileHandle.standardError.write(Data(("self-test: " + text + "\n").utf8))
    }

    private func check(_ what: String, _ ok: Bool, _ detail: String = "") {
        results.append((ok ? "PASS" : "FAIL", what, detail))
        say((ok ? "PASS " : "FAIL ") + what + (detail.isEmpty ? "" : " (" + detail + ")"))
        Log.info("self-test: " + (ok ? "PASS " : "FAIL ") + what + (detail.isEmpty ? "" : " (" + detail + ")"))
    }
    private func note(_ what: String, _ detail: String) { results.append(("INFO", what, detail)) }

    private func sleep(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    private func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            await sleep(0.1)
        }
        return condition()
    }

    /// The first message of the window to the page with this cmd after `from` (and `match`), within `seconds`.
    private func told(_ cmd: String, after from: Int, within seconds: Double, _ match: (JValue) -> Bool = { _ in true }) async -> JValue? {
        let end = Date().addingTimeInterval(seconds)
        while true {
            if messages.count > from { for m in messages[from...] where m["cmd"]?.string == cmd && match(m) { return m } }
            if Date() >= end { return nil }
            await sleep(0.1)
        }
    }

    private func js(_ code: String) async -> Any? {
        guard let web = shell?.webView else { return nil }
        return await withCheckedContinuation { (c: CheckedContinuation<Any?, Never>) in
            web.evaluateJavaScript(code) { result, error in c.resume(returning: error == nil ? result : nil) }
        }
    }

    private func jsAsync(_ body: String) async -> Any? {
        guard let web = shell?.webView else { return nil }
        return await withCheckedContinuation { (c: CheckedContinuation<Any?, Never>) in
            web.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let v): c.resume(returning: v)
                case .failure(let e): c.resume(returning: "error: " + e.localizedDescription)
                }
            }
        }
    }

    /// An expression of the page as an object (through JSON: what WebKit cannot hand over stays out).
    private func jsObject(_ expr: String) async -> [String: Any] {
        let r = await js("JSON.stringify((function () { try { return " + expr + "; } catch (e) { return { error: String(e) }; } })())")
        guard let s = r as? String, let d = s.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [:] }
        return o
    }

    private func jsTrue(_ expr: String, within seconds: Double) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if (await js("!!(" + expr + ")")) as? Bool == true { return true }
            await sleep(0.2)
        }
        return false
    }

    /// A message as the page sends it (through the bridge).
    private func pageSays(_ message: JValue) async {
        _ = await js("window.chrome.webview.postMessage(" + JSON.write(message) + "); true")
    }

    private func shot(_ name: String) async {
        guard let web = shell?.webView else { return }
        let image: NSImage? = await withCheckedContinuation { (c: CheckedContinuation<NSImage?, Never>) in
            web.takeSnapshot(with: nil) { img, _ in c.resume(returning: img) }
        }
        guard let img = image, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { check("screenshot " + name, false, "no image"); return }
        try? png.write(to: out.appendingPathComponent(name + ".png"))
    }

    private func run() async {
        guard let shell = shell else { return }
        say("waiting for the page (pageReady)")
        let ready = await until(90) { shell.pageReady }
        check("the page loads and reaches its window (pageReady)", ready)
        guard ready else { finish(); return }
        await sleep(1.5)
        say("asking the page about its world")
        let env = await jsObject("({ secure: window.isSecureContext, subtle: !!(window.crypto && crypto.subtle), idb: typeof indexedDB, platform: navigator.platform, desk: !!(window.chrome && chrome.webview && window.PKHost), version: (window.PKHost || {}).version, ua: navigator.userAgent, title: document.title })")
        note("the page's world", String(describing: env))
        check("a secure context (crypto, clipboard)", env["secure"] as? Bool == true)
        check("crypto.subtle (the checksum of a .pkd in the page)", env["subtle"] as? Bool == true)
        check("the page sees its desktop window (PKHost, chrome.webview)", env["desk"] as? Bool == true)
        check("the page has the program's version", env["version"] as? String == AppInfo.version, String(describing: env["version"] ?? "none"))
        if phase == 1 { await phaseOne(shell) } else { await phaseTwo(shell) }
        finish()
    }

    // ---- phase 1

    private func phaseOne(_ shell: Shell) async {
        say("storage: localStorage and IndexedDB")
        let ls = await js("(function () { try { localStorage.setItem('pk.mac.selftest', 'one'); return localStorage.getItem('pk.mac.selftest'); } catch (e) { return 'error: ' + e; } })()") as? String
        check("localStorage works", ls == "one", ls ?? "none")
        let idb = await jsAsync("return await new Promise(res => { const r = indexedDB.open('pk-mac-selftest', 1); r.onupgradeneeded = () => r.result.createObjectStore('s'); r.onerror = () => res('error: ' + r.error); r.onsuccess = () => { const db = r.result; const tx = db.transaction('s', 'readwrite'); tx.objectStore('s').put('one', 'mark'); tx.oncomplete = () => { db.close(); res('ok'); }; tx.onerror = () => res('error: ' + tx.error); }; });") as? String
        check("IndexedDB works (the page's own autosave)", idb == "ok", idb ?? "none")
        await shot("1-start")

        say("opening the example experiment file")
        // an experiment file of made-up data, opened as a double-click opens it
        let example = work.appendingPathComponent("Example run.pkd")
        let made = SelfTest.example()
        do {
            try made.pkd.write(to: example)
            try PkFile.validate(made.pkd)
            check("the example .pkd is written and reads back (zip, JSON, checksum)", true)
        } catch { check("the example .pkd is written and reads back (zip, JSON, checksum)", false, String(describing: error)); return }
        var from = messages.count
        shell.open([example])
        let batch = await told("openLocalBatch", after: from, within: 15)
        check("an experiment file goes to the page (openLocalBatch, kind pk)", JSON.write(batch ?? .null).contains("\"kind\":\"pk\""))
        let shown = await jsTrue("document.querySelectorAll('.ds-tab').length > 0", within: 20)
        check("the page shows its curves (a dataset tab)", shown)
        let recent = await told("recentFiles", after: from, within: 5) { JSON.write($0).contains("Example run.pkd") }
        check("it is among the recent files", recent != nil)
        await sleep(1)
        await shot("2-opened")

        say("Save")
        // Save (the page's key): the analysis into the file, the measured data byte for byte
        from = messages.count
        _ = await js("window.__pkShell.press('save')")
        let saved = await told("analysisSaved", after: from, within: 20)
        check("Save writes the analysis into the experiment file", saved?["ok"].map { JSON.write($0) } == "true", JSON.write(saved ?? .null))
        if let data = try? Data(contentsOf: example), let zip = try? ZipReader(data), let c = try? PkFile.read(zip, all: true) {
            check("the measured data stay byte for byte", c.runBytes == made.run)
            check("the checksum still matches", PkFile.hashOk(c))
            let a = c.analysisBytes.flatMap { try? JSON.parse($0) }
            check("analysis.json is there, format plate-kinetics-live-analysis/1", a?["format"]?.string == PkFile.analysisFormat)
            check("info.json says when the analysis was saved", c.info["analysisSavedAt"]?.string != nil && c.info["analysisSavedAt"]?.string == a?["savedAt"]?.string)
            let keys = a?.items?.prefix(4).map { $0.0 } ?? []
            check("analysis.json in the order of the Windows program", keys == ["format", "savedAt", "savedBy", "operator"], keys.joined(separator: ", "))
            let bak = URL(fileURLWithPath: example.path + ".bak")
            let hidden = (try? bak.resourceValues(forKeys: [.isHiddenKey]))?.isHidden ?? false
            check("the file before is kept as a hidden .bak", FileManager.default.fileExists(atPath: bak.path) && hidden)
        } else { check("the saved file reads back", false) }

        say("Save after a change elsewhere")
        // someone else changed the file: asked (the test says Overwrite), then saved
        if let data = try? Data(contentsOf: example) {
            await sleep(1.1)
            try? data.write(to: example)
            from = messages.count
            dialogs.removeAll()
            _ = await js("window.__pkShell.press('save')")
            let again = await told("analysisSaved", after: from, within: 20)
            check("a file changed elsewhere is asked about first", dialogs.contains("changed"))
            check("…and saved when the user says Overwrite", again?["ok"].map { JSON.write($0) } == "true")
        }

        say("a file not handed out")
        // a file the window did not hand out is never written
        let other = work.appendingPathComponent("Not handed out.pkd")
        try? made.pkd.write(to: other)
        from = messages.count
        await pageSays(J(["cmd": "saveAnalysisTo", "path": other.path, "analysis": J(["samples": J([:]), "groups": JValue.array([])])]))
        let refused = await told("analysisSaved", after: from, within: 10) { $0["path"]?.string == other.path }
        check("the page cannot have the window write a file it did not open", refused?["ok"].map { JSON.write($0) } == "false" && (try? Data(contentsOf: other)) == made.pkd)

        say("Save as")
        // Save as (the page's key): a new experiment file where the user says
        from = messages.count
        nextSaveName = "Example run copy.pkd"
        _ = await js("window.__pkShell.press('saveAs')")
        let copy = await told("analysisSaved", after: from, within: 20) { ($0["savedTo"]?.string ?? "").contains("copy") }
        let copyFile = work.appendingPathComponent("Example run copy.pkd")
        check("Save as writes a new experiment file with the analysis",
              copy != nil && (try? PkFile.validate(Data(contentsOf: copyFile))) != nil && (try? PkFile.read(ZipReader(Data(contentsOf: copyFile)), all: false))?.analysisBytes != nil)

        say("projects")
        // a project: asked where the first time, written without asking the next time; never over an experiment file
        var project = ZipWriter()
        project.add("README.txt", Data("self-test".utf8))
        project.add("project.json", Data("{\"format\":\"self-test\"}".utf8))
        let projectBytes = project.finish().base64EncodedString()
        from = messages.count
        nextSaveName = "Self-test project.pkd"
        await pageSays(J(["cmd": "saveProjectFile", "path": "", "suggestedName": "Self-test project.pkd", "base64": projectBytes, "keepPrevious": true]))
        let p1 = await told("projectSaved", after: from, within: 10)
        let projectFile = work.appendingPathComponent("Self-test project.pkd")
        check("a project is saved where the user says", p1?["ok"].map { JSON.write($0) } == "true" && FileManager.default.fileExists(atPath: projectFile.path), JSON.write(p1 ?? .null))
        from = messages.count
        let dialogsBefore = saveDialogs
        await pageSays(J(["cmd": "saveProjectFile", "path": projectFile.path, "suggestedName": "Self-test project.pkd", "base64": projectBytes, "keepPrevious": true]))
        let p2 = await told("projectSaved", after: from, within: 10)
        check("…and saved again into it without a dialog", p2?["ok"].map { JSON.write($0) } == "true" && saveDialogs == dialogsBefore)
        from = messages.count
        nextSaveName = "Example run.pkd"
        await pageSays(J(["cmd": "saveProjectFile", "path": "", "suggestedName": "x.pkd", "base64": projectBytes, "keepPrevious": true]))
        let p3 = await told("projectSaved", after: from, within: 10)
        check("a project never replaces an experiment file", p3?["ok"].map { JSON.write($0) } == "false" && PkFile.isExperiment(example))

        say("a download")
        // a download of the page (an export)
        from = messages.count
        _ = await js("(function () { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob(['a,b\\n1,2\\n'], { type: 'text/csv' })); a.download = 'Self-test export.csv'; document.body.appendChild(a); a.click(); a.remove(); return true; })()")
        let dl = await told("downloadSaved", after: from, within: 10)
        let csv = try? String(contentsOf: work.appendingPathComponent("Self-test export.csv"), encoding: .utf8)
        check("an export of the page is saved where the user says", dl?["ok"].map { JSON.write($0) } == "true" && csv == "a,b\n1,2\n", csv ?? "no file")

        say("PDF, A4 portrait")
        // PDF: A4 portrait of two pages, Letter landscape
        let pages = "<!DOCTYPE html><html><head><meta charset='utf-8'><style>@page{size:A4 portrait;margin:13mm 14mm}body{font:12pt -apple-system,sans-serif}h1{color:#077682}.next{page-break-before:always}</style></head><body><h1>Self-test report</h1><p>Made-up text. 孔板动力学分析。</p><table border='1'><tr><th>Well</th><th>Lag (h)</th></tr><tr><td>A1</td><td>4.5</td></tr></table><div class='next'><h1>Page 2</h1></div></body></html>"
        from = messages.count
        await pageSays(J(["cmd": "exportPdf", "html": pages, "filename": "Self-test A4.pdf", "landscape": false, "pageSize": "A4"]))
        let pdf1 = await told("pdfExported", after: from, within: 60)
        checkPdf(work.appendingPathComponent("Self-test A4.pdf"), pdf1, pages: 2, landscape: false, name: "3-pdf-a4")
        from = messages.count
        say("PDF, Letter landscape")
        await pageSays(J(["cmd": "exportPdf", "html": pages.replacingOccurrences(of: "size:A4 portrait", with: "size:Letter landscape"), "filename": "Self-test Letter", "landscape": true, "pageSize": "Letter"]))
        let pdf2 = await told("pdfExported", after: from, within: 60)
        checkPdf(work.appendingPathComponent("Self-test Letter.pdf"), pdf2, pages: 2, landscape: true, name: "3-pdf-letter")

        say("printing")
        // printing (the page prints through a hidden frame): to the system's printing; here into a PDF
        _ = await js("(function () { const f = document.createElement('iframe'); f.style.cssText = 'position:fixed;width:0;height:0;border:0'; document.body.appendChild(f); f.onload = () => f.contentWindow.print(); f.srcdoc = '<!DOCTYPE html><html><head><style>@page{size:A4 portrait}</style></head><body><h1>Print test</h1></body></html>'; return true; })()")
        let printed = await until(60) { FileManager.default.fileExists(atPath: self.out.appendingPathComponent("print.pdf").path) }
        check("the page's printing reaches the system's printing", printed)

        say("a web link")
        // a link to a web site: to the system's browser, never inside the program's window
        _ = await js("location.href = 'https://example.com/selftest'; true")
        await sleep(1.5)
        let still = (await js("location.protocol")) as? String
        check("a web link opens outside the program, the page stays", still == "pkapp:" && external.contains { $0.contains("example.com") }, (still ?? "") + " " + external.joined(separator: " "))

        say("zoom")
        // the window's zoom
        from = messages.count
        await pageSays(J(["cmd": "zoom", "to": 1.25]))
        let z = await told("zoomChanged", after: from, within: 5)
        check("zoom to 125 %", z?["zoom"].map { JSON.write($0) } == "1.25" && abs(Double(shell.webView.pageZoom) - 1.25) < 0.001, JSON.write(z ?? .null))
        await pageSays(J(["cmd": "zoom", "reset": true]))
        await sleep(0.5)

        say("the settings")
        // the program's settings, as the page's settings center reads and writes them
        from = messages.count
        await pageSays(J(["cmd": "api", "id": "t1", "method": "GET", "path": "/api/settings"]))
        let g = await told("apiResult", after: from, within: 5) { $0["id"]?.string == "t1" }
        check("the page reads the program's settings", g?["status"].map { JSON.write($0) } == "200" && g?["body"]?["update"]?["autoCheck"] != nil)
        from = messages.count
        await pageSays(J(["cmd": "api", "id": "t2", "method": "POST", "path": "/api/settings", "body": J(["update": J(["frequency": "weekly"])])]))
        let p = await told("apiResult", after: from, within: 5) { $0["id"]?.string == "t2" }
        check("…and changes one", p?["status"].map { JSON.write($0) } == "200" && shell.settings.frequency == "weekly")
        from = messages.count
        await pageSays(J(["cmd": "api", "id": "t3", "method": "POST", "path": "/api/settings", "body": J(["update": J(["frequency": "hourly"])])]))
        let bad = await told("apiResult", after: from, within: 5) { $0["id"]?.string == "t3" }
        check("…a value that is not allowed is refused", bad?["status"].map { JSON.write($0) } == "400" && shell.settings.frequency == "weekly")

        say("the check for updates")
        // the check for updates (GitHub may ask to wait: only noted)
        from = messages.count
        await pageSays(J(["cmd": "checkUpdate", "manual": true]))
        let upd = await told("updateInfo", after: from, within: 40)
        if let u = upd {
            let available = JSON.write(u["available"] ?? .null), newest = u["version"]?.string ?? "?", problem = u["error"]?.string ?? ""
            note("check for updates", "available " + available + ", newest " + newest + (problem.isEmpty ? "" : ", " + problem))
        }
        else { check("the check for updates answers", false) }

        say("changed measured data")
        // measured data changed after the run: not opened without asking (the test says no)
        let tampered = Data(String(decoding: made.run, as: UTF8.self).replacingOccurrences(of: "\"Sample P\"", with: "\"Sample Q\"").utf8)
        var zip = ZipWriter()
        zip.add("README.txt", PkFile.readme())
        zip.add("info.json", Data(JSON.bytes(made.info, indent: 1)))
        zip.add("run.json", tampered)
        let bent = work.appendingPathComponent("Changed run.pkd")
        try? zip.finish().write(to: bent)
        from = messages.count
        dialogs.removeAll()
        shell.open([bent])
        let opened = await told("openLocalBatch", after: from, within: 6)
        check("a file whose measured data were changed is asked about, and not opened on No", dialogs.contains("checksum") && opened == nil)

        say("About, settings, Chinese")
        // About, the settings center, the page in Chinese
        _ = await js("window.__pkShell.click('btnOffline')")
        _ = await jsTrue("document.querySelector('.modal-back .about')", within: 5)
        await sleep(0.6)
        await shot("4-about")
        _ = await js("(document.querySelector('.modal-back [data-cancel]') || {}).click && document.querySelector('.modal-back [data-cancel]').click(); true")
        await sleep(0.5)
        _ = await js("window.__pkShell.press('settings')")
        await sleep(1.2)
        await shot("5-settings")
        _ = await js("document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); true")
        await sleep(0.6)
        _ = await js("(document.querySelector('#langSeg [data-lang=\"zh\"]') || {}).click && document.querySelector('#langSeg [data-lang=\"zh\"]').click(); true")
        await sleep(1)
        check("the page's language reaches the program (menus in Chinese)", Lang.chinese)
        await shot("6-chinese")
        _ = await js("(document.querySelector('#langSeg [data-lang=\"en\"]') || {}).click && document.querySelector('#langSeg [data-lang=\"en\"]').click(); true")
        await sleep(0.5)

        say("the copy of the session")
        // the copy of the session the window keeps (the page writes it at most every 15 s)
        let mirrored = await until(25) { ((try? Data(contentsOf: shell.autosaveURL))?.count ?? 0) > 2 }
        check("the window keeps a copy of the session (autosave.json)", mirrored)
        let unsaved = await js("window.__pkShell.unsaved()")
        note("the page holds unsaved work", String(describing: unsaved ?? "?"))
    }

    private func checkPdf(_ file: URL, _ told: JValue?, pages: Int, landscape: Bool, name: String) {
        guard told?["ok"].map({ JSON.write($0) }) == "true", let doc = PDFDocument(url: file), let first = doc.page(at: 0) else {
            check("PDF " + file.lastPathComponent, false, JSON.write(told ?? .null))
            return
        }
        let box = first.bounds(for: .mediaBox)
        check("PDF " + file.lastPathComponent + ": " + String(pages) + " pages", doc.pageCount == pages, String(doc.pageCount) + " pages")
        check("PDF " + file.lastPathComponent + ": " + (landscape ? "landscape" : "portrait"), landscape ? box.width > box.height : box.height > box.width,
              String(format: "%.0f x %.0f pt", box.width, box.height))
        let image = first.thumbnail(of: NSSize(width: box.width * 2, height: box.height * 2), for: .mediaBox)
        if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: out.appendingPathComponent(name + ".png"))
        }
    }

    // ---- phase 2: a second start

    private func phaseTwo(_ shell: Shell) async {
        say("phase 2: what was kept")
        let ls = await js("localStorage.getItem('pk.mac.selftest')") as? String
        check("localStorage is kept from the last start", ls == "one", ls ?? "none")
        let idb = await jsAsync("return await new Promise(res => { const r = indexedDB.open('pk-mac-selftest', 1); r.onupgradeneeded = () => r.result.createObjectStore('s'); r.onerror = () => res('error'); r.onsuccess = () => { const db = r.result; try { const g = db.transaction('s').objectStore('s').get('mark'); g.onsuccess = () => { db.close(); res(String(g.result)); }; g.onerror = () => res('error'); } catch (e) { res('none: ' + e); } }; });") as? String
        check("IndexedDB is kept from the last start", idb == "one", idb ?? "none")
        check("the recent files are kept", messages.contains { $0["cmd"]?.string == "recentFiles" && JSON.write($0).contains("Example run.pkd") })
        check("the copy of the session is handed back (autosaveRestored)", messages.contains { $0["cmd"]?.string == "autosaveRestored" })
        let back = await jsTrue("document.querySelectorAll('.ds-tab').length > 0", within: 15)
        check("the session of the last start is back (a dataset tab)", back)
        check("the last start ended cleanly (no crash notice)", !messages.contains { $0["cmd"]?.string == "lastRunEnded" })
        await sleep(1)
        await shot("7-second-start")
    }

    // ---- the end

    private func finish() {
        say("writing the results and leaving")
        write()
        let failed = results.contains { $0.0 == "FAIL" }
        app?.endTest(failed ? 1 : 0)
    }

    private func write() {
        let lines = results.map { $0.0 + "  " + $0.1 + ($0.2.isEmpty ? "" : "  [" + $0.2 + "]") }
        let head = AppInfo.name + " " + AppInfo.version + " self-test, phase " + String(phase) + ", macOS " + ProcessInfo.processInfo.operatingSystemVersionString + "\n"
        try? (head + lines.joined(separator: "\n") + "\n").write(to: out.appendingPathComponent("results-phase" + String(phase) + ".txt"), atomically: true, encoding: .utf8)
        let json = results.map { ["result": $0.0, "check": $0.1, "detail": $0.2] }
        if let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted]) { try? data.write(to: out.appendingPathComponent("results-phase" + String(phase) + ".json")) }
        let told = messages.map { m -> String in
            let cmd = m["cmd"]?.string ?? "?"
            let ok = m["ok"].map { " ok=" + JSON.write($0) } ?? ""
            return cmd + ok
        }
        try? told.joined(separator: "\n").write(to: out.appendingPathComponent("messages-phase" + String(phase) + ".txt"), atomically: true, encoding: .utf8)
    }

    // ---- the example: a made-up run of a 96-well plate (no real measurement)

    static func example() -> (pkd: Data, run: Data, info: JValue) {
        let cycles = 40
        let seconds = (0..<cycles).map { JValue.num(Double($0 * 900)) }
        var wells: [JValue] = []
        for r in 0..<8 {
            for c in 0..<12 {
                let id = String(Character(UnicodeScalar(UInt8(65 + r)))) + String(c + 1)
                let kind = c < 3 ? 0 : c < 6 ? 1 : 2
                let lag: Double = kind == 0 ? 3.0 + Double(r) * 0.3 : 6.0 + Double(r) * 0.4
                let height: Double = kind == 0 ? 42000 : kind == 1 ? 26000 : 0
                var y: [JValue] = []
                for k in 0..<cycles {
                    let t = Double(k) * 0.25
                    let wiggle: Double = 15 * sin(Double(k * 7 + r * 3 + c))
                    let rise: Double = height / (1 + exp(-(t - lag) / 0.9))
                    let value: Double = 1800 + rise + wiggle
                    y.append(.num(value.rounded()))
                }
                wells.append(J(["id": id, "content": kind == 0 ? "Sample P" : kind == 1 ? "Sample S" : "Negative", "y": JValue.array(y)]))
            }
        }
        let run: JValue = J(["key": "Example", "id": "example-run-1", "startedAt": "2026-01-20T09:30:00", "protocol": "Example protocol",
                             "excitation": "485", "emission": "520", "plate": J(["rows": 8, "cols": 12]), "seconds": JValue.array(seconds),
                             "cyclesComplete": cycles, "channels": JValue.array([J(["channel": "485/520", "wells": JValue.array(wells)])])])
        let runBytes = Data(JSON.bytes(run))
        let info: JValue = J(["format": PkFile.format, "program": "Plate Kinetics Live", "version": AppInfo.version, "experimentId": "example",
                              "runId": "example-run-1", "name": "Example run",
                              "instrument": J(["model": "Example reader", "serial": "", "software": "", "softwareVersion": ""]),
                              "startedAt": "2026-01-20T09:30:00+08:00", "endedAt": "2026-01-20T19:15:00+08:00", "timeZone": "UTC+08:00",
                              "status": "completed", "statusText": J(["en": "Completed", "zh": "已完成"]), "cycles": J(["done": cycles, "planned": cycles]),
                              "interruption": nil, "operator": "", "runSha256": PkFile.sha256(runBytes), "sealedAt": "2026-01-20T19:15:00+08:00",
                              "analysisSavedAt": nil])
        var zip = ZipWriter()
        zip.add("README.txt", PkFile.readme())
        zip.add("info.json", Data(JSON.bytes(info, indent: 1)))
        zip.add("run.json", runBytes)
        return (zip.finish(), runBytes, info)
    }
}
