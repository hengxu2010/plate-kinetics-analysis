// Updates from GitHub, by the same rules as the Windows program (Updater.cs). What it trusts, and nothing else:
// - the latest release of this program's own repository as api.github.com tells it (https);
// - the Mac package PlateKineticsAnalysis-macOS.zip of that release, fetched from github.com through redirects that stay
//   with GitHub (github.com, *.githubusercontent.com);
// - whose SHA-256 the release publishes: SHA256SUMS.txt, PlateKineticsAnalysis-macOS.zip.sha256, a line in the release
//   notes, or the digest GitHub keeps of the uploaded file. Without one the new version is only announced.
// "Update now": downloaded, its SHA-256 checked, unpacked; the program in it must be this program (the same bundle
// identifier), of the version announced, with an intact code signature. It then takes the place of this one (the old
// one goes to the Trash) and is started; the page asked about unsaved work before. Where this program cannot be replaced
// (a folder it may not write, or macOS runs it from a hidden copy because it was never moved out of Downloads) the
// release page is offered instead.
import AppKit
import CryptoKit

/// A text handed from a download's thread to the one waiting for it.
final class TextBox: @unchecked Sendable { var text: String? }

struct UpdateFound {
    var available = false
    var version = ""
    var notes = ""
    var url = ""
    var assetURL: URL?
    var sha256: String?
    var errorEn: String?
    var errorZh: String?
}

final class Updater: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 15 * 60
        config.httpAdditionalHeaders = ["User-Agent": "PlateKineticsAnalysis-mac/" + AppInfo.version]
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()
    private var progress: ((Int) -> Void)?
    private var finished: ((URL?, Error?) -> Void)?
    private var download: URLSessionDownloadTask?

    // ---- the check

    /// Asks GitHub for the newest release (beta: pre-releases too) and says whether it is newer than this version.
    func check(beta: Bool, skipped: [String], manual: Bool, done: @escaping (UpdateFound) -> Void) {
        let base = "https://api.github.com/repos/" + AppInfo.repository + "/releases"
        var request = URLRequest(url: URL(string: beta ? base + "?per_page=20" : base + "/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { data, response, error in
            // (read on a thread of its own: the session's queue must stay free for the SHA-256 files read below)
            DispatchQueue.global(qos: .utility).async { done(self.answer(data, response, error, skipped: skipped, manual: manual)) }
        }.resume()
    }

    private func answer(_ data: Data?, _ response: URLResponse?, _ error: Error?, skipped: [String], manual: Bool) -> UpdateFound {
        var found = UpdateFound()
        if let error = error {
            found.errorEn = "GitHub cannot be reached (" + error.localizedDescription + ")"
            found.errorZh = "连不上 GitHub（" + error.localizedDescription + "）"
            return found
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let data = data, let json = try? JSONSerialization.jsonObject(with: data) else {
            let busy = status == 403 || status == 429
            found.errorEn = busy ? "GitHub asks to wait a little (too many checks): try again later" : "GitHub gave no answer that can be read (HTTP " + String(status) + ")"
            found.errorZh = busy ? "GitHub 要求稍等（检查太频繁），请稍后再试" : "GitHub 的回答无法读取（HTTP " + String(status) + "）"
            return found
        }
        var release: [String: Any]?
        if let one = json as? [String: Any] { release = one }
        else if let list = json as? [[String: Any]] {
            release = list.filter { ($0["draft"] as? Bool) != true }
                .max { Updater.compare(Updater.tagVersion($0["tag_name"] as? String), Updater.tagVersion($1["tag_name"] as? String)) < 0 }
        }
        guard let r = release else { return found }
        let version = Updater.tagVersion(r["tag_name"] as? String)
        found.version = version
        found.notes = String(((r["body"] as? String) ?? "").prefix(4000))
        if let page = r["html_url"] as? String, page.hasPrefix("https://github.com/" + AppInfo.repository + "/") { found.url = page }
        else { found.url = "https://github.com/" + AppInfo.repository + "/releases" }
        guard Updater.compare(version, AppInfo.version) > 0 else { return found }
        if !manual && skipped.contains(version) { return found }
        found.available = true
        let assets = (r["assets"] as? [[String: Any]]) ?? []
        let prefix = "https://github.com/" + AppInfo.repository + "/releases/download/"
        if let a = assets.first(where: { ($0["name"] as? String) == AppInfo.updateAsset }), let link = a["browser_download_url"] as? String,
           link.hasPrefix(prefix), let url = URL(string: link) {
            found.assetURL = url
            found.sha256 = publishedSha(assets: assets, notes: found.notes, digest: a["digest"] as? String, prefix: prefix)
        }
        return found
    }

    /// The SHA-256 the release gives for the Mac package: SHA256SUMS.txt, the package's .sha256, a line of the release
    /// notes, or GitHub's digest of the upload. Read on the calling thread (a background one).
    private func publishedSha(assets: [[String: Any]], notes: String, digest: String?, prefix: String) -> String? {
        func text(_ name: String) -> String? {
            guard let a = assets.first(where: { ($0["name"] as? String) == name }), let link = a["browser_download_url"] as? String,
                  link.hasPrefix(prefix), let url = URL(string: link) else { return nil }
            let wait = DispatchSemaphore(value: 0)
            let box = TextBox()
            session.dataTask(with: url) { data, response, _ in
                if (response as? HTTPURLResponse)?.statusCode == 200, let data = data, data.count < 1_000_000 { box.text = String(data: data, encoding: .utf8) }
                wait.signal()
            }.resume()
            _ = wait.wait(timeout: .now() + 30)
            return box.text
        }
        func line(in body: String?) -> String? {
            guard let body = body else { return nil }
            for raw in body.components(separatedBy: .newlines) {
                let parts = raw.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "*" })
                if parts.count >= 2, parts.last.map(String.init) == AppInfo.updateAsset, let h = parts.first, Updater.isSha(String(h)) { return h.lowercased() }
            }
            return nil
        }
        if let h = line(in: text("SHA256SUMS.txt")) { return h }
        if let own = text(AppInfo.updateAsset + ".sha256") {
            let h = own.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
            if Updater.isSha(h) { return h.lowercased() }
        }
        if let h = line(in: notes) { return h }
        if let d = digest, d.hasPrefix("sha256:"), Updater.isSha(String(d.dropFirst(7))) { return String(d.dropFirst(7)).lowercased() }
        return nil
    }

    static func isSha(_ s: String) -> Bool { s.count == 64 && s.allSatisfy { $0.isHexDigit } }

    /// "v3.24.3" -> "3.24.3".
    static func tagVersion(_ tag: String?) -> String {
        var t = (tag ?? "").trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("v") || t.hasPrefix("V") { t.removeFirst() }
        return t
    }

    /// The order of two versions (3.24.3 < 3.24.10 < 3.25.0; a fourth part 0 is no part).
    static func compare(_ a: String, _ b: String) -> Int {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix(while: { $0.isNumber })) ?? 0 } }
        let x = parts(a), y = parts(b)
        for k in 0..<max(x.count, y.count) {
            let p = k < x.count ? x[k] : 0, q = k < y.count ? y[k] : 0
            if p != q { return p < q ? -1 : 1 }
        }
        return 0
    }

    // ---- where this program is

    /// Why this copy of the program cannot be replaced by an update here ((English, Chinese)); nil when it can.
    static func cannotReplace() -> (String, String)? {
        let app = Bundle.main.bundleURL
        if app.path.contains("/AppTranslocation/") {
            return ("macOS runs this program from a hidden copy: move it into the Applications folder, open it from there, then update",
                    "macOS 正从一个隐藏的副本运行本程序：请先把它拖进“应用程序”文件夹，从那里打开，再更新")
        }
        if !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) {
            return ("this account may not change the folder of the program (" + app.deletingLastPathComponent().path + "): download the new version from the release page",
                    "这个账户不能修改程序所在的文件夹（" + app.deletingLastPathComponent().path + "）：请从发布页下载新版本")
        }
        return nil
    }

    // ---- "Update now"

    func cancel() { download?.cancel() }

    /// Downloads the package (progress 0-100 on a background thread), then done(file, error).
    func fetch(_ url: URL, progress: @escaping (Int) -> Void, done: @escaping (URL?, Error?) -> Void) {
        self.progress = progress
        self.finished = done
        let task = session.downloadTask(with: url)
        download = task
        task.resume()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress?(Int(min(100, totalBytesWritten * 100 / totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // (the file is gone once this returns: moved to a folder of its own first)
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            finished?(nil, PkProblem("the download failed (HTTP " + String(status) + ")", "下载失败（HTTP " + String(status) + "）"))
            finished = nil
            return
        }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pka-update-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let kept = folder.appendingPathComponent(AppInfo.updateAsset)
            try FileManager.default.moveItem(at: location, to: kept)
            finished?(kept, nil)
        } catch { finished?(nil, error) }
        finished = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, task is URLSessionDownloadTask else { return }
        finished?(nil, error)
        finished = nil
    }

    /// Only redirects that stay with GitHub, over https.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let host = request.url?.host?.lowercased() ?? ""
        let ok = request.url?.scheme == "https" && (host == "github.com" || host == "api.github.com" || host.hasSuffix(".githubusercontent.com"))
        if !ok { Log.warning("an update redirect to " + host + " was not followed") }
        completionHandler(ok ? request : nil)
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// The downloaded package checked and unpacked: the new program, ready to take this one's place.
    static func unpack(_ zip: URL, sha256 expected: String, version: String) throws -> URL {
        let got = try sha256(of: zip)
        guard got == expected.lowercased() else {
            throw PkProblem("the downloaded file does not have the SHA-256 the release publishes: not installed",
                            "下载的文件和发布页公布的 SHA-256 不一致：没有安装")
        }
        let folder = zip.deletingLastPathComponent().appendingPathComponent("unpacked", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path]) == 0 else {
            throw PkProblem("the downloaded package could not be unpacked", "下载的安装包没法解开")
        }
        let apps = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "app" } ?? []
        guard apps.count == 1, let app = apps.first, let bundle = Bundle(url: app) else {
            throw PkProblem("the package holds no program", "安装包里没有程序")
        }
        guard bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw PkProblem("the package holds another program: not installed", "安装包里是别的程序：没有安装")
        }
        let v = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
        guard compare(v, version) == 0 else {
            throw PkProblem("the package holds version " + v + ", not " + version + ": not installed", "安装包里是 " + v + " 版，不是 " + version + "：没有安装")
        }
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) == 0 else {
            throw PkProblem("the program in the package is damaged (its code signature does not match): not installed",
                            "安装包里的程序已损坏（代码签名对不上）：没有安装")
        }
        return app
    }

    /// The new program takes the place of this one (this one goes to the Trash); returns where it is now.
    static func replace(with fresh: URL) throws -> URL {
        let fm = FileManager.default
        let current = Bundle.main.bundleURL
        let folder = current.deletingLastPathComponent()
        let aside = folder.appendingPathComponent("." + current.lastPathComponent + ".old-" + String(UUID().uuidString.prefix(6)))
        try fm.moveItem(at: current, to: aside)
        do {
            try fm.moveItem(at: fresh, to: current)
        } catch {
            try? fm.moveItem(at: aside, to: current)
            throw error
        }
        if (try? fm.trashItem(at: aside, resultingItemURL: nil)) == nil { try? fm.removeItem(at: aside) }
        return current
    }

    /// Starts the program at `app` once this process has ended.
    static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.3; done; /usr/bin/open \"$0\"", app.path, String(ProcessInfo.processInfo.processIdentifier)]
        try? p.run()
    }
}
