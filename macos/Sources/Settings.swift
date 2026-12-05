// The program's own settings (settings.json in its folder), which the page shows as categories of its settings center
// through {cmd: "api"} - the same routes and answers as the Windows program (SettingsSections.cs), of the items that
// mean something on a Mac:
//   "update":  {"autoCheck", "frequency": "start"|"daily"|"weekly", "channel": "stable"|"beta", "skipped": [versions],
//               "lastCheck"}                                    (lastCheck kept by the program)
//   "network": {"offline"}                                      (the proxy is the system's: macOS settings)
//   "log":     {"level": "normal"|"verbose", "verboseUntil"}    (verbose ends by itself 24 hours after it was chosen)
import Foundation

struct ApiError: Error {
    let status: Int
    let en: String
    let zh: String?
    var field: String?
    init(_ status: Int, _ en: String, _ zh: String? = nil, field: String? = nil) { self.status = status; self.en = en; self.zh = zh; self.field = field }
}

final class ProgramSettings {
    let file: URL
    private(set) var current: [String: Any]

    static func defaults() -> [String: Any] {
        [
            "version": 1,
            "update": ["autoCheck": true, "frequency": "daily", "channel": "stable", "skipped": [String](), "lastCheck": NSNull()] as [String: Any],
            "network": ["offline": false] as [String: Any],
            "log": ["level": "normal", "verboseUntil": NSNull()] as [String: Any],
        ]
    }

    init(file: URL) {
        self.file = file
        current = ProgramSettings.defaults()
        if let data = try? Data(contentsOf: file), let read = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            current = (try? normalize(read, strict: false)) ?? ProgramSettings.defaults()
        } else if FileManager.default.fileExists(atPath: file.path) {
            Log.warning("the settings file cannot be read: the defaults are used (the file is kept as settings.json.broken)")
            try? FileManager.default.removeItem(at: file.appendingPathExtension("broken"))
            try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("broken"))
        }
        expireVerbose()
    }

    private func section(_ name: String) -> [String: Any] { current[name] as? [String: Any] ?? [:] }

    var autoCheck: Bool { section("update")["autoCheck"] as? Bool ?? true }
    var frequency: String { section("update")["frequency"] as? String ?? "daily" }
    var channel: String { section("update")["channel"] as? String ?? "stable" }
    var skipped: [String] { section("update")["skipped"] as? [String] ?? [] }
    var lastCheck: Date? { Clock.parse(section("update")["lastCheck"] as? String) }
    var offline: Bool { section("network")["offline"] as? Bool ?? false }
    var verbose: Bool { expireVerbose(); return section("log")["level"] as? String == "verbose" }

    /// A check for updates is due now (the setting "how often", from the last check).
    func checkDue(_ now: Date = Date()) -> Bool {
        guard autoCheck, !offline else { return false }
        guard let last = lastCheck else { return true }
        switch frequency {
        case "start": return true
        case "weekly": return now.timeIntervalSince(last) >= 7 * 86400 - 3600
        default: return now.timeIntervalSince(last) >= 86400 - 3600
        }
    }

    /// The answer to {cmd: "api", method, path, body}: (status, body).
    func answer(method: String, path: String, body: Any?) -> (Int, JValue) {
        do {
            switch path {
            case "/api/settings":
                if method == "GET" { expireVerbose(); return (200, JValue.from(current)) }
                if method == "POST" {
                    guard let posted = body as? [String: Any] else { throw ApiError(400, "the settings must be a JSON object") }
                    try update(posted)
                    return (200, JValue.from(current))
                }
                throw ApiError(405, "method not allowed")
            case "/api/settings/defaults":
                guard method == "GET" else { throw ApiError(405, "method not allowed") }
                return (200, JValue.from(ProgramSettings.defaults()))
            default:
                throw ApiError(404, "not found")
            }
        } catch let e as ApiError {
            var fields: [(String, JValue)] = [("error", .string(e.en))]
            if let zh = e.zh { fields.append(("errorZh", .string(zh))) }
            if let f = e.field { fields.append(("field", .string(f))) }
            return (e.status, .object(fields))
        } catch {
            return (500, J(["error": String(describing: error)]))
        }
    }

    /// POST /api/settings: the items given replace those kept, section by section; a value that is not allowed is
    /// refused (400, with "field"), and nothing is changed then.
    func update(_ posted: [String: Any]) throws {
        var next = current
        for (key, value) in posted where key != "version" {
            guard var kept = next[key] as? [String: Any] else { continue }       // (unknown sections are ignored)
            guard let given = value as? [String: Any] else { throw ApiError(400, key + " must be an object", field: key) }
            for (k, v) in given { kept[k] = v }
            next[key] = kept
        }
        // "verbose" chosen now: for 24 hours from now
        if let log = posted["log"] as? [String: Any], log["level"] as? String == "verbose", var kept = next["log"] as? [String: Any] {
            kept["verboseUntil"] = Clock.iso(Date().addingTimeInterval(24 * 3600))
            next["log"] = kept
        }
        let normalized = try normalize(next, strict: true)
        try save(normalized)
        current = normalized
        Log.verbose = verbose
        Log.info("the settings were changed: " + posted.keys.sorted().joined(separator: ", "))
    }

    /// Notes when the last check for updates was made.
    func recordCheck(_ at: Date) {
        var u = section("update")
        u["lastCheck"] = Clock.iso(at)
        current["update"] = u
        try? save(current)
    }

    /// A version the user chose to skip ("Later"): not offered by itself again.
    func skip(_ version: String) {
        let v = version.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard !v.isEmpty, !skipped.contains(v) else { return }
        var u = section("update")
        u["skipped"] = Array((skipped + [v]).suffix(20))
        current["update"] = u
        try? save(current)
    }

    func setAutoCheck(_ on: Bool) {
        var u = section("update")
        u["autoCheck"] = on
        current["update"] = u
        try? save(current)
    }

    @discardableResult private func expireVerbose() -> Bool {
        var l = section("log")
        guard l["level"] as? String == "verbose" else { return false }
        if let until = Clock.parse(l["verboseUntil"] as? String), until > Date() { return false }
        l["level"] = "normal"
        l["verboseUntil"] = NSNull()
        current["log"] = l
        try? save(current)
        return true
    }

    private func save(_ settings: [String: Any]) throws {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
            try SafeFile.write(file, data, keepBackup: false)
        } catch {
            let (en, zh) = FileProblem.words(error)
            throw ApiError(500, "the settings could not be saved (" + en + ")", "设置没能保存（" + zh + "）")
        }
    }

    /// Every item there and of the right kind. strict: a wrong value is refused (ApiError 400); else it falls back to
    /// the default.
    private func normalize(_ raw: [String: Any], strict: Bool) throws -> [String: Any] {
        var result = ProgramSettings.defaults()
        func refuse(_ field: String, _ en: String, _ zh: String) throws {
            if strict { throw ApiError(400, field + " " + en, field + " " + zh, field: field) }
        }
        func isBool(_ v: Any?) -> Bool { if let n = v as? NSNumber { return CFGetTypeID(n) == CFBooleanGetTypeID() }; return v is Bool }

        var update = result["update"] as! [String: Any]
        if let u = raw["update"] as? [String: Any] {
            if let v = u["autoCheck"] { if isBool(v) { update["autoCheck"] = (v as? Bool) ?? false } else { try refuse("update.autoCheck", "must be true or false", "必须是 true 或 false") } }
            if let v = u["frequency"] { if let s = v as? String, ["start", "daily", "weekly"].contains(s) { update["frequency"] = s } else { try refuse("update.frequency", "must be start, daily or weekly", "只能是 start、daily 或 weekly") } }
            if let v = u["channel"] { if let s = v as? String, ["stable", "beta"].contains(s) { update["channel"] = s } else { try refuse("update.channel", "must be stable or beta", "只能是 stable 或 beta") } }
            if let v = u["skipped"] {
                if let list = v as? [Any] {
                    var versions: [String] = []
                    for x in list {
                        if let s = x as? String, s.range(of: "^\\d+\\.\\d+\\.\\d+(\\.\\d+)?$", options: .regularExpression) != nil {
                            if !versions.contains(s) { versions.append(s) }
                        } else { try refuse("update.skipped", "must list version numbers (3.24.3)", "只能列版本号（比如 3.24.3）") }
                    }
                    update["skipped"] = Array(versions.suffix(20))
                } else { try refuse("update.skipped", "must be a list", "必须是一个列表") }
            }
            if let s = u["lastCheck"] as? String, Clock.parse(s) != nil { update["lastCheck"] = s }
        }
        // (the time of the last check is the program's own: a POST does not set it)
        if strict { update["lastCheck"] = section("update")["lastCheck"] ?? NSNull() }
        result["update"] = update

        var network = result["network"] as! [String: Any]
        if let n = raw["network"] as? [String: Any], let v = n["offline"] {
            if isBool(v) { network["offline"] = (v as? Bool) ?? false } else { try refuse("network.offline", "must be true or false", "必须是 true 或 false") }
        }
        result["network"] = network

        var log = result["log"] as! [String: Any]
        if let l = raw["log"] as? [String: Any] {
            if let v = l["level"] { if let s = v as? String, ["normal", "verbose"].contains(s) { log["level"] = s } else { try refuse("log.level", "must be normal or verbose", "只能是 normal 或 verbose") } }
            if let s = l["verboseUntil"] as? String, Clock.parse(s) != nil { log["verboseUntil"] = s }
            if log["level"] as? String != "verbose" { log["verboseUntil"] = NSNull() }
        }
        result["log"] = log
        return result
    }
}
