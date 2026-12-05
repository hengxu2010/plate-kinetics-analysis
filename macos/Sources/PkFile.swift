// The files of Plate Kinetics: the experiment file ".pkd" (format "plate-kinetics-live/1", made by the instrument
// programs: README.txt, info.json, run.json - the measured data, sealed with their SHA-256 in info.json - and, once
// analysed, analysis.json) and the project ".pkd" of the analysis page (README.txt and project.json). The same rules as
// the Windows program (PkFile.cs, Experiments.Normalized): run.json and every entry this program does not know are kept
// byte for byte; a file of a newer format is refused; an analysis is written as Python's json.dumps(indent=1).
import Foundation
import CryptoKit

struct PkProblem: Error, CustomStringConvertible {
    let description: String
    let zh: String
    var newer = false
    init(_ en: String, _ zh: String, newer: Bool = false) { self.description = en; self.zh = zh; self.newer = newer }
}

/// What an experiment file holds: info.json as read (its items in their order), the bytes of run.json and of
/// analysis.json, and the entries this program does not know (kept as they are).
struct PkContents {
    var info: JValue
    var infoText: String
    var runBytes: Data
    var analysisBytes: Data?
    var others: [(String, Data)]
}

enum PkFile {
    static let format = "plate-kinetics-live/1"
    static let analysisFormat = "plate-kinetics-live-analysis/1"
    static let maxEntry = 512 << 20
    static let maxProjectPart = 256 << 20        // the largest part of a project the page opens again
    static let known: Set<String> = ["README.txt", "info.json", "run.json", "analysis.json"]

    static let newer = PkProblem("Made by a newer version of Plate Kinetics Live - please update",
                                 "此文件由更新版本的 Plate Kinetics Live 生成，请先更新程序。", newer: true)

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The project of a project .pkd (its project.json as text); nil for a zip that is no project.
    static func projectText(_ zip: ZipReader) throws -> String? {
        guard let entry = zip.entry("project.json") else { return nil }
        let bytes = try zip.bytes(entry, most: maxProjectPart * 4)
        guard let text = String(data: bytes, encoding: .utf8) else { throw PkProblem("project.json is not UTF-8 text", "project.json 不是 UTF-8 文本") }
        return text
    }

    /// "plate-kinetics-live/1" -> 1; -1 when it is not of that prefix.
    static func major(_ format: String?, _ prefix: String) -> Int {
        guard let f = format, f.hasPrefix(prefix) else { return -1 }
        var rest = String(f.dropFirst(prefix.count))
        if let dot = rest.firstIndex(of: ".") { rest = String(rest[..<dot]) }
        guard !rest.isEmpty, rest.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(rest) else { return -1 }
        return n
    }

    static func checkFormat(_ info: JValue) throws {
        let m = major(info["format"]?.string, "plate-kinetics-live/")
        if m < 0 { throw PkProblem("not a Plate Kinetics Live experiment file", "这不是 Plate Kinetics Live 的实验文件") }
        if m > 1 { throw newer }
    }

    /// An analysis without a format counts as format 1; a higher major one is refused.
    static func checkAnalysisFormat(_ analysis: JValue) throws {
        guard let f = analysis["format"], !f.isNull else { return }
        let m = major(f.string, "plate-kinetics-live-analysis/")
        if m < 0 { throw PkProblem("not an analysis of Plate Kinetics Live", "这不是 Plate Kinetics Live 的分析") }
        if m > 1 { throw newer }
    }

    /// An experiment file read: info.json, run.json and (when there) analysis.json; with all, the other entries too.
    static func read(_ zip: ZipReader, all: Bool) throws -> PkContents {
        guard let infoBytes = try zip.bytes("info.json", most: maxEntry) else {
            throw PkProblem("not a Plate Kinetics Live experiment file: no info.json", "这不是 Plate Kinetics Live 的实验文件：没有 info.json")
        }
        guard let infoText = String(data: infoBytes, encoding: .utf8) else { throw PkProblem("info.json is not UTF-8 text", "info.json 不是 UTF-8 文本") }
        let info = try JSON.parse(infoBytes)
        guard info.isObject else { throw PkProblem("info.json is not a JSON object", "info.json 不是 JSON 对象") }
        try checkFormat(info)
        guard let run = try zip.bytes("run.json", most: maxEntry) else {
            throw PkProblem("not a Plate Kinetics Live experiment file: no run.json", "这不是 Plate Kinetics Live 的实验文件：没有 run.json")
        }
        let analysis = try zip.bytes("analysis.json", most: maxEntry)
        var others: [(String, Data)] = []
        if all {
            for e in zip.entries where !known.contains(e.name) && !e.name.isEmpty && !e.name.hasSuffix("/") {
                let bytes = try zip.bytes(e, most: maxEntry)
                others.append((e.name, bytes))
            }
        }
        return PkContents(info: info, infoText: infoText, runBytes: run, analysisBytes: analysis, others: others)
    }

    /// Whether run.json has the SHA-256 that info.json gives (a file of an earlier version without it passes).
    static func hashOk(_ c: PkContents) -> Bool {
        guard let expected = c.info["runSha256"]?.string, !expected.isEmpty else { return true }
        return sha256(c.runBytes).caseInsensitiveCompare(expected) == .orderedSame
    }

    /// Whether the bytes are a complete experiment file this program reads, with its measured data as sealed.
    static func validate(_ data: Data) throws {
        let c = try read(ZipReader(data), all: true)
        guard JSON.isObject(c.runBytes) else { throw PkProblem("run.json is not a JSON object", "run.json 不是 JSON 对象") }
        guard hashOk(c) else { throw PkProblem("run.json does not have the checksum in info.json", "run.json 与 info.json 里的校验值不一致") }
    }

    /// Whether the file is an experiment file (a zip with run.json).
    static func isExperiment(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]), let zip = try? ZipReader(data) else { return false }
        return zip.entry("run.json") != nil
    }

    /// The experiment file again with this analysis: README.txt and info.json made again (its analysisSavedAt from the
    /// analysis), run.json and the other entries byte for byte.
    static func withAnalysis(_ c: PkContents, _ analysis: JValue) -> Data {
        let savedAt = analysis["savedAt"] ?? .null
        let info = c.info.setting("analysisSavedAt", savedAt)
        var zip = ZipWriter()
        zip.add("README.txt", readme())
        zip.add("info.json", Data(JSON.bytes(info, indent: 1)))
        zip.add("run.json", c.runBytes)
        zip.add("analysis.json", Data(JSON.bytes(analysis, indent: 1)))
        for (name, bytes) in c.others where !known.contains(name) { zip.add(name, bytes) }
        return zip.finish()
    }

    /// An analysis as it is kept: format, savedAt (now), savedBy (the analysis' own, else this user on this Mac),
    /// operator, samples, groups, notes, settings, results, then what else the page sent (not "rev").
    static func normalized(_ posted: JValue, savedBy: String) throws -> JValue {
        guard let items = posted.items else { throw PkProblem("the analysis must be a JSON object", "分析必须是 JSON 对象") }
        try checkAnalysisFormat(posted)
        func item(_ key: String) -> JValue? { if let v = posted[key], !v.isNull { return v }; return nil }
        var by = savedBy
        if let own = posted["savedBy"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !own.isEmpty { by = plain(own, 200) }
        var op: JValue = .null
        if let o = item("operator")?.string { op = .string(plain(o, 100)) }
        let samples = item("samples") ?? .object([]), groups = item("groups") ?? .array([])
        let notes = item("notes") ?? .string(""), settings = item("settings") ?? .object([]), results = item("results") ?? .array([])
        guard samples.isObject else { throw PkProblem("samples must be an object (well -> name)", "samples 必须是对象（孔 → 名称）") }
        guard groups.isArray else { throw PkProblem("groups must be a list", "groups 必须是列表") }
        guard results.isArray else { throw PkProblem("results must be a list", "results 必须是列表") }
        guard settings.isObject else { throw PkProblem("settings must be an object", "settings 必须是对象") }
        var out: [(String, JValue)] = [
            ("format", .string(analysisFormat)), ("savedAt", .string(Clock.now())), ("savedBy", .string(by)), ("operator", op),
            ("samples", samples), ("groups", groups), ("notes", notes), ("settings", settings), ("results", results),
        ]
        let taken = Set(out.map { $0.0 })
        for (k, v) in items where !taken.contains(k) && k != "rev" { out.append((k, v)) }
        return .object(out)
    }

    /// Text without control characters, trimmed, at most `length` characters.
    static func plain(_ text: String, _ length: Int) -> String {
        let cleaned = String(text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
            .trimmingCharacters(in: .whitespaces)
        return cleaned.count > length ? String(cleaned.prefix(length)).trimmingCharacters(in: .whitespaces) : cleaned
    }

    /// README.txt of an experiment file (as the Windows program writes it: a byte order mark, Windows line ends).
    static func readme() -> Data {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(readmeText.replacingOccurrences(of: "\n", with: "\r\n").utf8))
        return data
    }

    static let readmeText: String =
        "Plate Kinetics Live 实验文件（.pkd）\n" +
        "\n" +
        "这是一个普通的 zip 压缩包，任何解压软件都能打开。双击会用 Plate Kinetics Live 打开。\n" +
        "  info.json      实验信息：名称、仪器、开始和结束时间、状态、轮数、校验码\n" +
        "  run.json       原始数据（每个孔每一轮的读数、时间、温度），实验结束时封存\n" +
        "  analysis.json  保存的分析：样本名、分组、备注、分析设置和结果（保存过才有）\n" +
        "  README.txt     本说明\n" +
        "\n" +
        "校验：run.json 的 SHA-256 应等于 info.json 里的 runSha256；不相等，说明原始数据在记录之后被改动过。\n" +
        "格式：plate-kinetics-live/1\n" +
        "\n" +
        "\n" +
        "Plate Kinetics Live experiment file (.pkd)\n" +
        "\n" +
        "This is an ordinary zip archive: any zip program opens it. A double-click opens it in Plate Kinetics Live.\n" +
        "  info.json      About the experiment: name, instrument, start and end, status, cycles, checksum\n" +
        "  run.json       The raw data (the reading of every well in every cycle, times, temperatures), sealed when the\n" +
        "                 experiment ended\n" +
        "  analysis.json  The saved analysis: sample names, groups, notes, analysis settings and results (after a save)\n" +
        "  README.txt     This text\n" +
        "\n" +
        "Check: the SHA-256 of run.json must equal runSha256 in info.json. If it does not, the raw data were changed after\n" +
        "they were recorded.\n" +
        "Format: plate-kinetics-live/1\n"
}

/// Writing a file so that a power cut or a full disk never leaves it half written: the bytes go to a file beside it,
/// are flushed to the disk and read back (and checked, for a .pkd) before that file takes the place of the old one; the
/// old one stays beside it as a hidden "<name>.bak" when asked.
enum SafeFile {
    static let backupSuffix = ".bak"

    static func write(_ url: URL, _ data: Data, validate: ((Data) throws -> Void)? = nil, keepBackup: Bool) throws {
        let fm = FileManager.default
        let folder = url.deletingLastPathComponent()
        let temp = folder.appendingPathComponent("." + url.lastPathComponent + ".saving-" + String(UUID().uuidString.prefix(8)))
        do {
            try data.write(to: temp, options: [.withoutOverwriting])
            let handle = try FileHandle(forUpdating: temp)
            try handle.synchronize()
            try handle.close()
            let back = try Data(contentsOf: temp)
            guard back == data else { throw PkProblem("the file read back is not what was written (the disk?)", "写入后读回的内容不一致（磁盘有问题？）") }
            if let validate = validate { try validate(back) }
            if keepBackup && fm.fileExists(atPath: url.path) {
                var bak = URL(fileURLWithPath: url.path + backupSuffix)
                try? fm.removeItem(at: bak)
                try fm.copyItem(at: url, to: bak)
                var values = URLResourceValues()
                values.isHidden = true
                try? bak.setResourceValues(values)
            }
            if rename(temp.path, url.path) != 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
    }
}
