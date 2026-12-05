// Zip files as the .pkd files are: entries stored or deflated, no zip64 (an experiment file is far below 4 GB).
// Reading trusts nothing a file says: an entry is unpacked at most to the size the file gives for it and to a limit of
// the caller's, and its CRC-32 must match. Writing: deflated entries (stored when that is not smaller), names in UTF-8.
import Foundation
import Compression

struct ZipProblem: Error, CustomStringConvertible {
    let description: String
}

struct ZipEntry {
    let name: String
    let method: UInt16
    let crc: UInt32
    let compressedSize: Int
    let size: Int
    let localOffset: Int
}

struct ZipReader {
    let data: Data
    let entries: [ZipEntry]

    init(_ data: Data) throws {
        self.data = data
        let b = [UInt8](data)
        func u16(_ at: Int) -> Int { Int(b[at]) | Int(b[at + 1]) << 8 }
        func u32(_ at: Int) -> Int { Int(b[at]) | Int(b[at + 1]) << 8 | Int(b[at + 2]) << 16 | Int(b[at + 3]) << 24 }
        guard b.count >= 22 else { throw ZipProblem(description: "not a zip file (too short)") }
        // the end of the central directory: its signature within the last 64 KB (a comment may follow it)
        var end = -1
        var at = b.count - 22
        let lowest = max(0, b.count - 22 - 65535)
        while at >= lowest {
            if b[at] == 0x50, b[at + 1] == 0x4B, b[at + 2] == 0x05, b[at + 3] == 0x06 { end = at; break }
            at -= 1
        }
        guard end >= 0 else { throw ZipProblem(description: "not a zip file") }
        let count = u16(end + 10), size = u32(end + 12), offset = u32(end + 16)
        if count == 0xFFFF || size == 0xFFFFFFFF || offset == 0xFFFFFFFF { throw ZipProblem(description: "a zip64 file is not read here") }
        guard offset + size <= end else { throw ZipProblem(description: "the zip file's directory is damaged") }
        var list: [ZipEntry] = []
        var p = offset
        for _ in 0..<count {
            guard p + 46 <= b.count, u32(p) == 0x02014B50 else { throw ZipProblem(description: "the zip file's directory is damaged") }
            let flags = u16(p + 8), method = UInt16(u16(p + 10))
            let crc = UInt32(truncatingIfNeeded: u32(p + 16))
            let csize = u32(p + 20), usize = u32(p + 24)
            let nameLength = u16(p + 28), extraLength = u16(p + 30), commentLength = u16(p + 32)
            let local = u32(p + 42)
            guard p + 46 + nameLength <= b.count else { throw ZipProblem(description: "the zip file's directory is damaged") }
            let nameBytes = b[(p + 46)..<(p + 46 + nameLength)]
            // (bit 11: UTF-8; without it the names of the .pkd files are plain ASCII all the same)
            let name = (flags & 0x800) != 0 ? String(decoding: nameBytes, as: UTF8.self)
                : (String(bytes: nameBytes, encoding: .utf8) ?? String(bytes: nameBytes, encoding: .isoLatin1) ?? "")
            if (flags & 0x1) != 0 { throw ZipProblem(description: "an encrypted zip file is not read here") }
            list.append(ZipEntry(name: name, method: method, crc: crc, compressedSize: csize, size: usize, localOffset: local))
            p += 46 + nameLength + extraLength + commentLength
        }
        entries = list
    }

    func entry(_ name: String) -> ZipEntry? { entries.first(where: { $0.name == name }) }

    /// The bytes of an entry: at most `most` (else a ZipProblem: too large), never more than its size in the file, and
    /// only when their CRC-32 is the one the file gives.
    func bytes(_ e: ZipEntry, most: Int) throws -> Data {
        guard e.size <= most else { throw ZipProblem(description: e.name + " is too large") }
        let b = data
        guard e.localOffset + 30 <= b.count else { throw ZipProblem(description: e.name + ": the zip file is damaged") }
        let start = b.startIndex + e.localOffset
        func u16(_ at: Int) -> Int { Int(b[start + at]) | Int(b[start + at + 1]) << 8 }
        guard b[start] == 0x50, b[start + 1] == 0x4B, b[start + 2] == 0x03, b[start + 3] == 0x04 else {
            throw ZipProblem(description: e.name + ": the zip file is damaged")
        }
        let from = e.localOffset + 30 + u16(26) + u16(28)
        guard from + e.compressedSize <= b.count else { throw ZipProblem(description: e.name + ": the zip file is cut off") }
        let packed = b.subdata(in: (b.startIndex + from)..<(b.startIndex + from + e.compressedSize))
        let out: Data
        switch e.method {
        case 0:
            out = packed
        case 8:
            out = try Zip.inflate(packed, limit: e.size)
        default:
            throw ZipProblem(description: e.name + ": a zip method this program does not read (" + String(e.method) + ")")
        }
        guard out.count == e.size else { throw ZipProblem(description: e.name + " holds another size than the zip file says") }
        guard Zip.crc32(out) == e.crc else { throw ZipProblem(description: e.name + ": its checksum in the zip file does not match (damaged)") }
        return out
    }

    func bytes(_ name: String, most: Int) throws -> Data? {
        guard let e = entry(name) else { return nil }
        return try bytes(e, most: most)
    }
}

struct ZipWriter {
    private var body = Data()
    private var directory = Data()
    private var count = 0

    /// One entry (a file; names with '/' between folders).
    mutating func add(_ name: String, _ content: Data, date: Date = Date()) {
        let nameBytes = Data(name.utf8)
        let crc = Zip.crc32(content)
        var method: UInt16 = 8
        var packed = Zip.deflate(content)
        if packed == nil || packed!.count >= content.count { method = 0; packed = content }
        let stored = packed!
        let (time, day) = Zip.dosTime(date)
        let utf8Flag: UInt16 = name.utf8.contains(where: { $0 >= 0x80 }) ? 0x800 : 0
        let offset = body.count

        var local = Data()
        local.le32(0x04034B50); local.le16(20); local.le16(utf8Flag); local.le16(method)
        local.le16(time); local.le16(day); local.le32(crc)
        local.le32(UInt32(stored.count)); local.le32(UInt32(content.count))
        local.le16(UInt16(nameBytes.count)); local.le16(0)
        local.append(nameBytes)
        body.append(local)
        body.append(stored)

        var central = Data()
        central.le32(0x02014B50); central.le16(0x031E); central.le16(20); central.le16(utf8Flag); central.le16(method)
        central.le16(time); central.le16(day); central.le32(crc)
        central.le32(UInt32(stored.count)); central.le32(UInt32(content.count))
        central.le16(UInt16(nameBytes.count)); central.le16(0); central.le16(0); central.le16(0); central.le16(0)
        central.le32(UInt32(0o100644) << 16)
        central.le32(UInt32(offset))
        central.append(nameBytes)
        directory.append(central)
        count += 1
    }

    /// The zip file's bytes.
    func finish() -> Data {
        var out = body
        let at = out.count
        out.append(directory)
        var end = Data()
        end.le32(0x06054B50); end.le16(0); end.le16(0)
        end.le16(UInt16(count)); end.le16(UInt16(count))
        end.le32(UInt32(directory.count)); end.le32(UInt32(at)); end.le16(0)
        out.append(end)
        return out
    }
}

extension Data {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { for k in 0..<4 { append(UInt8((v >> (8 * UInt32(k))) & 0xFF)) } }
}

enum Zip {
    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for byte in raw { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFFFFFF
    }

    static func dosTime(_ date: Date) -> (UInt16, UInt16) {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year: Int = max(1980, min(2107, parts.year ?? 1980))
        let hour: Int = parts.hour ?? 0, minute: Int = parts.minute ?? 0, second: Int = parts.second ?? 0
        let month: Int = parts.month ?? 1, dayOfMonth: Int = parts.day ?? 1
        let time: Int = (hour << 11) | (minute << 5) | (second / 2)
        let day: Int = ((year - 1980) << 9) | (month << 5) | dayOfMonth
        return (UInt16(time), UInt16(day))
    }

    /// Raw deflate (RFC 1951), as zip files keep it.
    static func deflate(_ data: Data) -> Data? {
        if data.isEmpty { return Data([0x03, 0x00]) }
        return run(data, COMPRESSION_STREAM_ENCODE, limit: Int.max)
    }

    /// Raw deflate unpacked: at most `limit` bytes (a file that unpacks to more is refused, whatever it says of itself).
    static func inflate(_ data: Data, limit: Int) throws -> Data {
        if data.isEmpty { throw ZipProblem(description: "an empty deflated entry") }
        guard let out = run(data, COMPRESSION_STREAM_DECODE, limit: limit) else {
            throw ZipProblem(description: "an entry cannot be unpacked (damaged, or larger than it says)")
        }
        return out
    }

    private static func run(_ input: Data, _ operation: compression_stream_operation, limit: Int) -> Data? {
        let chunk = 1 << 16
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, operation, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { buffer.deallocate() }
        var out = Data()
        let ok: Bool = input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.pointee.src_ptr = base
            stream.pointee.src_size = raw.count
            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = chunk
                let status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunk - stream.pointee.dst_size
                if produced > 0 {
                    if out.count + produced > limit { return false }
                    out.append(buffer, count: produced)
                }
                if status == COMPRESSION_STATUS_END { return true }
                if status != COMPRESSION_STATUS_OK { return false }
                // (no input left and nothing more made: a stream that is cut off)
                if produced == 0 && stream.pointee.src_size == 0 { return false }
            }
        }
        return ok ? out : nil
    }
}
