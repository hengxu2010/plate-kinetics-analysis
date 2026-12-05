// Small parts every other file uses: the language of the program's own words, the clock as the files write it, the
// log, the program's folders and its name and version.
import AppKit
import SystemConfiguration

/// The program as the bundle says it.
enum AppInfo {
    static let name = "Plate Kinetics Analysis"
    static let appName = "PlateKineticsAnalysis"          // as the Windows program names itself (PKHost.appName)
    static let repository = "hengxu2010/plate-kinetics-analysis"
    static let updateAsset = "PlateKineticsAnalysis-macOS.zip"

    /// "3.24.3": the one version number of the page and the programs.
    static var version: String {
        let v = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
        return v.isEmpty ? "0.0.0" : v
    }

    /// Where the program's own files are (settings, recent files, the copy of the session):
    /// ~/Library/Application Support/Plate Kinetics Analysis. The self-test gives a folder of its own.
    static var dataFolderOverride: URL?
    static var dataFolder: URL {
        if let own = dataFolderOverride { return own }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(name, isDirectory: true)
    }

    /// ~/Library/Logs/Plate Kinetics Analysis (Console shows it there); the self-test's own folder in a test.
    static var logFolder: URL {
        if let own = dataFolderOverride { return own.appendingPathComponent("Logs", isDirectory: true) }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return library.appendingPathComponent("Logs", isDirectory: true).appendingPathComponent(name, isDirectory: true)
    }

    /// "user (Mac)": who saved an analysis, as the Windows program writes it ("user (PC)").
    static func userOnMachine() -> String {
        let user = NSUserName()
        let mac = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? ""
        if user.isEmpty { return mac }
        return mac.isEmpty ? user : user + " (" + mac + ")"
    }
}

/// The language of the program's dialogs and menus: the page's choice once it said it ({cmd: "language"}), before that
/// the system's.
enum Lang {
    static var chinese: Bool = {
        guard let first = Locale.preferredLanguages.first?.lowercased() else { return false }
        return first.hasPrefix("zh")
    }()
}

/// The words of the program in the language in use: Chinese, else English.
func T(_ zh: String, _ en: String) -> String { Lang.chinese ? zh : en }

/// Times as the files write them: "2026-12-05T09:30:00+08:00" (the computer's own time with its offset).
enum Clock {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssxxx"
        return f
    }()
    private static let parser: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func iso(_ date: Date) -> String { formatter.string(from: date) }
    static func now() -> String { iso(Date()) }
    static func parse(_ text: String?) -> Date? {
        guard let text = text, !text.isEmpty else { return nil }
        return parser.date(from: text)
    }
}

/// The program's log (analysis.log in the log folder): one line for each thing done or gone wrong, never the data.
/// Written by one queue; a log over 2 MB is moved aside at the start (one old copy).
enum Log {
    private static let queue = DispatchQueue(label: "log")
    private static var handle: FileHandle?
    private static var path: URL?
    static var verbose = false

    static var file: URL? { path }

    static func open(_ url: URL) {
        queue.sync {
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let attributes = try? fm.attributesOfItem(atPath: url.path), let size = attributes[.size] as? NSNumber, size.intValue > 2_000_000 {
                let old = url.appendingPathExtension("1")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) { _ = fm.createFile(atPath: url.path, contents: nil) }
            handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
            path = url
        }
    }

    static func info(_ text: String) { write("INFO ", text) }
    static func warning(_ text: String) { write("WARN ", text) }
    static func error(_ text: String) { write("ERROR", text) }
    static func detail(_ text: String) { if verbose { write("DEBUG", text) } }

    /// The self-test: every line also printed at once (a crash must not take the last lines with it).
    static var echo = false

    private static func write(_ level: String, _ text: String) {
        // (a path in the user's home folder is written as ~/...: the log may be passed on)
        let home = NSHomeDirectory()
        let line = Clock.now() + " " + level + " " + text.replacingOccurrences(of: home, with: "~") + "\n"
        if echo { FileHandle.standardError.write(Data(("log: " + line).utf8)) }
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            try? handle?.write(contentsOf: data)
        }
    }

    /// Waits until every line given so far is written.
    static func flush() { queue.sync { try? handle?.synchronize() } }
}

/// What went wrong with a file, in words a user can act on ((English, Chinese)): no permission, a disk that is full or
/// read-only, a folder that is gone; else the system's own words.
enum FileProblem {
    static func words(_ error: Error) -> (String, String) {
        let ns = error as NSError
        var posix: Int32 = 0
        if ns.domain == NSPOSIXErrorDomain { posix = Int32(ns.code) }
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError, under.domain == NSPOSIXErrorDomain { posix = Int32(under.code) }
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: posix = EACCES
            case NSFileWriteOutOfSpaceError: posix = ENOSPC
            case NSFileWriteVolumeReadOnlyError: posix = EROFS
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: posix = ENOENT
            default: break
            }
        }
        switch posix {
        case EACCES, EPERM:
            return ("there is no permission to write there: choose another folder (macOS may also ask in System Settings > Privacy & Security > Files and Folders)",
                    "没有在这里写入的权限：请换一个文件夹（也可能需要在“系统设置 → 隐私与安全性 → 文件和文件夹”里允许）")
        case ENOSPC:
            return ("the disk is full: make room or save somewhere else", "磁盘已满：请腾出空间，或者存到别处")
        case EROFS:
            return ("the disk is read-only: save somewhere else", "这个磁盘是只读的：请存到别处")
        case ENOENT:
            return ("the file or its folder is not there any more (moved, renamed or the disk was removed)",
                    "文件或它所在的文件夹已经不在了（被移动、改名，或者磁盘被拔掉了）")
        default:
            let text = ns.localizedDescription
            return (text, text)
        }
    }
}
