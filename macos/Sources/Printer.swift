// Reports of the page on paper and as PDF files. The page hands a finished document (HTML whose @page rule names the
// paper: A4 or Letter, portrait or landscape); it is laid out in a web view of its own, outside the screen, that runs no
// script, and printed by macOS: into the PDF file the user chose ({cmd: "exportPdf"}), or with the system's print
// dialog, which can also save a PDF ({cmd: "printHtml"}, what the page's "Print" asks of its window.print()).
import AppKit
import WebKit

@MainActor
final class Printer: NSObject, WKNavigationDelegate {
    private var window: NSWindow?
    private var view: WKWebView?
    private var loaded: ((Bool) -> Void)?
    private var done: ((Bool, String?) -> Void)?
    private var target: URL?
    private var timer: Timer?

    /// The paper the document names in its @page rule: ("A4" | "Letter", landscape).
    static func paper(of html: String) -> (String, Bool) {
        guard let at = html.range(of: "@page") else { return ("A4", false) }
        let rule = html[at.upperBound...].prefix(200).lowercased()
        let size = rule.range(of: "size:").map { String(rule[$0.upperBound...].prefix(40)) } ?? ""
        return (size.contains("letter") ? "Letter" : "A4", size.contains("landscape"))
    }

    /// The document as a PDF file at `to` (no dialog), or - `to` nil - on paper with the print dialog over `parent`.
    /// done(ok, error) on the main thread; a cancelled print dialog is (false, nil).
    func run(html: String, to: URL?, paper: String, landscape: Bool, parent: NSWindow?, done: @escaping (Bool, String?) -> Void) {
        guard self.done == nil else { done(false, T("另一个打印或 PDF 还没有完成", "another print or PDF is still being made")); return }
        self.done = done
        self.target = to
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let (w, h): (CGFloat, CGFloat) = paper == "Letter" ? (816, 1056) : (794, 1123)
        let size = landscape ? NSSize(width: h, height: w) : NSSize(width: w, height: h)
        let view = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        view.navigationDelegate = self
        // a window of its own, outside every screen and invisible: the web view lays the report out there
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.contentView = view
        window.orderBack(nil)
        self.window = window
        self.view = view
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finish(false, T("PDF 在 120 秒内没有完成", "the PDF was not finished within 120 seconds")) }
        }
        loaded = { [weak self] ok in
            guard let self = self else { return }
            guard ok else { self.finish(false, T("报告无法排版，没有生成 PDF", "the report could not be laid out; no PDF was written")); return }
            // (a moment for the layout before macOS asks for the pages)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                self.printNow(paper: paper, landscape: landscape, parent: parent)
            }
        }
        view.loadHTMLString(html, baseURL: URL(string: "about:blank"))
    }

    private func printNow(paper: String, landscape: Bool, parent: NSWindow?) {
        guard let view = view, let window = window else { return }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.paperSize = paper == "Letter" ? NSSize(width: 612, height: 792) : NSSize(width: 595.28, height: 841.89)
        info.orientation = landscape ? .landscape : .portrait
        // (the document's @page rule sets its margins: none of the printer's on top)
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        if let target = target {
            info.jobDisposition = .save
            info.dictionary().setObject(target, forKey: NSPrintInfo.AttributeKey.jobSavingURL.rawValue as NSString)
        }
        let operation = view.printOperation(with: info)
        operation.showsPrintPanel = target == nil
        operation.showsProgressPanel = false
        operation.view?.frame = view.bounds
        operation.runModal(for: target == nil ? (parent ?? window) : window, delegate: self,
                           didRun: #selector(printed(_:success:contextInfo:)), contextInfo: nil)
    }

    @objc private func printed(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        var ok = success
        var error: String?
        if let target = target {
            let size = ((try? FileManager.default.attributesOfItem(atPath: target.path))?[.size] as? NSNumber)?.intValue ?? 0
            ok = success && size > 0
            error = ok ? nil : T("PDF 没有写成", "the PDF was not written")
        }
        // (the window is put away only after the print operation has let go of it: ordered out inside this callback,
        // AppKit's window management stops the program)
        let result = ok, problem = error
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            self.finish(result, problem)
        }
    }

    private func finish(_ ok: Bool, _ error: String?) {
        timer?.invalidate()
        timer = nil
        let callback = done
        done = nil
        loaded = nil
        view?.navigationDelegate = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        view = nil
        callback?(ok, error)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { let f = loaded; loaded = nil; f?(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { let f = loaded; loaded = nil; f?(false) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { let f = loaded; loaded = nil; f?(false) }
}
