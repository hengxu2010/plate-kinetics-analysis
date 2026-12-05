// JSON that keeps the order of an object's items and the text of a number, as the page and Python write them: an
// analysis saved into an experiment file reads as the Windows program writes it (format, savedAt, savedBy, ... in that
// order; Python's json.dumps(value, ensure_ascii=False, indent=1)), and info.json is written again with its items as they
// were. Messages to the page are written with it too (a run read from a file goes in as its own text: .raw).
import Foundation

indirect enum JValue {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JValue])
    case object([(String, JValue)])
    /// JSON text put in as it is (only for messages to the page, of text that was checked to be JSON).
    case raw(String)

    subscript(key: String) -> JValue? {
        if case .object(let items) = self { return items.first(where: { $0.0 == key })?.1 }
        return nil
    }
    var string: String? { if case .string(let s) = self { return s }; return nil }
    var items: [(String, JValue)]? { if case .object(let o) = self { return o }; return nil }
    var list: [JValue]? { if case .array(let a) = self { return a }; return nil }
    var isObject: Bool { if case .object = self { return true }; return false }
    var isArray: Bool { if case .array = self { return true }; return false }
    var isNull: Bool { if case .null = self { return true }; return false }

    /// The object with the item key set to value: where it was, else at the end.
    func setting(_ key: String, _ value: JValue) -> JValue {
        guard case .object(var items) = self else { return self }
        if let at = items.firstIndex(where: { $0.0 == key }) { items[at].1 = value } else { items.append((key, value)) }
        return .object(items)
    }

    /// A value of Foundation (what JSONSerialization gives, or Swift's own String, Bool, Int, Double, arrays and
    /// dictionaries; nil and NSNull: null). The items of a dictionary in the order of their names.
    static func from(_ any: Any?) -> JValue {
        guard let any = any else { return .null }
        if let v = any as? JValue { return v }
        if any is NSNull { return .null }
        if let s = any as? String { return .string(s) }
        if type(of: any) == Bool.self, let b = any as? Bool { return .bool(b) }
        if type(of: any) == Int.self, let i = any as? Int { return .number(String(i)) }
        if type(of: any) == Int64.self, let i = any as? Int64 { return .number(String(i)) }
        if type(of: any) == Double.self, let d = any as? Double { return num(d) }
        if let n = any as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
            if CFNumberIsFloatType(n) { return num(n.doubleValue) }
            return .number(n.stringValue)
        }
        if let a = any as? [Any] { return .array(a.map { from($0) }) }
        if let o = any as? [String: Any] { return .object(o.keys.sorted().map { ($0, from(o[$0])) }) }
        if let u = any as? URL { return .string(u.path) }
        return .string(String(describing: any))
    }

    static func num(_ d: Double) -> JValue {
        guard d.isFinite else { return .null }
        if d == d.rounded(), abs(d) < 1e15 { return .number(String(Int64(d))) }
        return .number(String(d))
    }
}

/// An object of JSON written in the order given: J(["cmd": "projectSaved", "ok": true, "path": path]).
func J(_ pairs: KeyValuePairs<String, Any?>) -> JValue {
    .object(pairs.map { ($0.key, JValue.from($0.value)) })
}

struct JSONProblem: Error, CustomStringConvertible {
    let description: String
}

enum JSON {
    // ---- reading

    static func parse(_ data: Data) throws -> JValue {
        var p = Parser(bytes: [UInt8](data))
        return try p.document()
    }

    static func parse(_ text: String) throws -> JValue { try parse(Data(text.utf8)) }

    /// Whether the bytes are one JSON object (quick: Foundation's own reader).
    static func isObject(_ data: Data) -> Bool {
        (try? JSONSerialization.jsonObject(with: data, options: [])) is [String: Any]
    }

    private struct Parser {
        let bytes: [UInt8]
        var i = 0

        init(bytes: [UInt8]) {
            self.bytes = bytes
            if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { i = 3 }   // (a byte order mark)
        }

        mutating func document() throws -> JValue {
            let v = try value(0)
            space()
            guard i == bytes.count else { throw problem("more after the end of the JSON") }
            return v
        }

        func problem(_ what: String) -> JSONProblem { JSONProblem(description: "not JSON: " + what + " (at byte " + String(i) + ")") }

        mutating func space() {
            while i < bytes.count {
                let c = bytes[i]
                if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { i += 1 } else { break }
            }
        }

        mutating func value(_ depth: Int) throws -> JValue {
            guard depth < 400 else { throw problem("nested too deeply") }
            space()
            guard i < bytes.count else { throw problem("it ends too early") }
            switch bytes[i] {
            case 0x7B: // {
                i += 1
                var items: [(String, JValue)] = []
                space()
                if i < bytes.count, bytes[i] == 0x7D { i += 1; return .object(items) }
                while true {
                    space()
                    guard i < bytes.count, bytes[i] == 0x22 else { throw problem("a name was expected") }
                    let key = try string()
                    space()
                    guard i < bytes.count, bytes[i] == 0x3A else { throw problem("':' was expected") }
                    i += 1
                    let v = try value(depth + 1)
                    if let at = items.firstIndex(where: { $0.0 == key }) { items[at].1 = v } else { items.append((key, v)) }
                    space()
                    guard i < bytes.count else { throw problem("it ends too early") }
                    if bytes[i] == 0x2C { i += 1; continue }
                    if bytes[i] == 0x7D { i += 1; return .object(items) }
                    throw problem("',' or '}' was expected")
                }
            case 0x5B: // [
                i += 1
                var list: [JValue] = []
                space()
                if i < bytes.count, bytes[i] == 0x5D { i += 1; return .array(list) }
                while true {
                    list.append(try value(depth + 1))
                    space()
                    guard i < bytes.count else { throw problem("it ends too early") }
                    if bytes[i] == 0x2C { i += 1; continue }
                    if bytes[i] == 0x5D { i += 1; return .array(list) }
                    throw problem("',' or ']' was expected")
                }
            case 0x22:
                return .string(try string())
            case 0x74:
                try word("true"); return .bool(true)
            case 0x66:
                try word("false"); return .bool(false)
            case 0x6E:
                try word("null"); return .null
            default:
                return .number(try number())
            }
        }

        mutating func word(_ w: String) throws {
            let u = Array(w.utf8)
            guard i + u.count <= bytes.count, Array(bytes[i..<(i + u.count)]) == u else { throw problem("unknown word") }
            i += u.count
        }

        mutating func number() throws -> String {
            let start = i
            if i < bytes.count, bytes[i] == 0x2D { i += 1 }
            func digits() -> Int { let s = i; while i < bytes.count, bytes[i] >= 0x30, bytes[i] <= 0x39 { i += 1 }; return i - s }
            guard i < bytes.count else { throw problem("a number was expected") }
            if bytes[i] == 0x30 { i += 1 } else if digits() == 0 { throw problem("a value was expected") }
            if i < bytes.count, bytes[i] == 0x2E { i += 1; if digits() == 0 { throw problem("digits after '.' were expected") } }
            if i < bytes.count, bytes[i] == 0x65 || bytes[i] == 0x45 {
                i += 1
                if i < bytes.count, bytes[i] == 0x2B || bytes[i] == 0x2D { i += 1 }
                if digits() == 0 { throw problem("digits of the exponent were expected") }
            }
            return String(decoding: bytes[start..<i], as: UTF8.self)
        }

        mutating func hex4() throws -> UInt32 {
            guard i + 4 <= bytes.count else { throw problem("\\u needs 4 digits") }
            var v: UInt32 = 0
            for k in 0..<4 {
                let c = bytes[i + k]
                v <<= 4
                switch c {
                case 0x30...0x39: v |= UInt32(c - 0x30)
                case 0x41...0x46: v |= UInt32(c - 0x41 + 10)
                case 0x61...0x66: v |= UInt32(c - 0x61 + 10)
                default: throw problem("\\u needs hex digits")
                }
            }
            i += 4
            return v
        }

        mutating func string() throws -> String {
            i += 1                                // the opening quote
            var out: [UInt8] = []
            var start = i
            func scalar(_ v: UInt32, into out: inout [UInt8]) {
                let s = Unicode.Scalar(v) ?? Unicode.Scalar(UInt32(0xFFFD))!
                out.append(contentsOf: Array(String(Character(s)).utf8))
            }
            while true {
                guard i < bytes.count else { throw problem("a text does not end") }
                let c = bytes[i]
                if c == 0x22 {
                    out.append(contentsOf: bytes[start..<i])
                    i += 1
                    return String(decoding: out, as: UTF8.self)
                }
                if c != 0x5C { i += 1; continue }
                out.append(contentsOf: bytes[start..<i])
                i += 1
                guard i < bytes.count else { throw problem("a text does not end") }
                let e = bytes[i]
                i += 1
                switch e {
                case 0x22: out.append(0x22)
                case 0x5C: out.append(0x5C)
                case 0x2F: out.append(0x2F)
                case 0x62: out.append(0x08)
                case 0x66: out.append(0x0C)
                case 0x6E: out.append(0x0A)
                case 0x72: out.append(0x0D)
                case 0x74: out.append(0x09)
                case 0x75:
                    var v = try hex4()
                    if v >= 0xD800 && v <= 0xDBFF {
                        // a pair: the second half must follow; half a pair alone becomes U+FFFD
                        if i + 6 <= bytes.count, bytes[i] == 0x5C, bytes[i + 1] == 0x75 {
                            let save = i
                            i += 2
                            let low = try hex4()
                            if low >= 0xDC00 && low <= 0xDFFF { v = 0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00) } else { i = save; v = 0xFFFD }
                        } else { v = 0xFFFD }
                    } else if v >= 0xDC00 && v <= 0xDFFF { v = 0xFFFD }
                    scalar(v, into: &out)
                default: throw problem("an unknown escape")
                }
                start = i
            }
        }
    }

    // ---- writing

    /// As Python's json.dumps(value, ensure_ascii=False, indent=indent) writes it; indent nil: compact, no spaces.
    static func write(_ value: JValue, indent: Int? = nil) -> String {
        String(decoding: bytes(value, indent: indent), as: UTF8.self)
    }

    static func bytes(_ value: JValue, indent: Int? = nil) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(4096)
        emit(value, indent, 0, &out)
        return out
    }

    private static func newline(_ indent: Int?, _ level: Int, _ out: inout [UInt8]) {
        guard let n = indent else { return }
        out.append(0x0A)
        out.append(contentsOf: repeatElement(UInt8(0x20), count: n * level))
    }

    private static func emit(_ v: JValue, _ indent: Int?, _ level: Int, _ out: inout [UInt8]) {
        switch v {
        case .null: out.append(contentsOf: Array("null".utf8))
        case .bool(let b): out.append(contentsOf: Array((b ? "true" : "false").utf8))
        case .number(let s): out.append(contentsOf: Array(s.utf8))
        case .raw(let s): out.append(contentsOf: Array(s.utf8))
        case .string(let s): quote(s, &out)
        case .array(let list):
            if list.isEmpty { out.append(0x5B); out.append(0x5D); return }
            out.append(0x5B)
            for (k, x) in list.enumerated() {
                if k > 0 { out.append(0x2C) }
                newline(indent, level + 1, &out)
                emit(x, indent, level + 1, &out)
            }
            newline(indent, level, &out)
            out.append(0x5D)
        case .object(let items):
            if items.isEmpty { out.append(0x7B); out.append(0x7D); return }
            out.append(0x7B)
            for (k, item) in items.enumerated() {
                if k > 0 { out.append(0x2C) }
                newline(indent, level + 1, &out)
                quote(item.0, &out)
                out.append(0x3A)
                if indent != nil { out.append(0x20) }
                emit(item.1, indent, level + 1, &out)
            }
            newline(indent, level, &out)
            out.append(0x7D)
        }
    }

    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    private static func quote(_ s: String, _ out: inout [UInt8]) {
        out.append(0x22)
        for c in s.utf8 {
            switch c {
            case 0x22: out.append(0x5C); out.append(0x22)
            case 0x5C: out.append(0x5C); out.append(0x5C)
            case 0x0A: out.append(0x5C); out.append(0x6E)
            case 0x0D: out.append(0x5C); out.append(0x72)
            case 0x09: out.append(0x5C); out.append(0x74)
            case 0x08: out.append(0x5C); out.append(0x62)
            case 0x0C: out.append(0x5C); out.append(0x66)
            case 0x00..<0x20:
                out.append(contentsOf: Array("\\u00".utf8))
                out.append(hexDigits[Int(c >> 4)])
                out.append(hexDigits[Int(c & 0x0F)])
            default: out.append(c)
            }
        }
        out.append(0x22)
    }
}
