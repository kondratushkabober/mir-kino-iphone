import Foundation

enum ZipRead {
    static func text(in file: URL, named wanted: String) throws -> String {
        let data = try Data(contentsOf: file, options: [.mappedIfSafe])
        guard let entry = find(data, name: wanted) else { throw SdbError("В пакете нет config.xml") }
        if entry.uncompSize <= 0 || entry.uncompSize > 256 * 1024 {
            throw SdbError("config.xml не читается")
        }
        let raw = try bytes(data, entry)
        guard let text = String(data: raw, encoding: .utf8) else { throw SdbError("config.xml не читается") }
        return text
    }

    private struct Entry {
        let method: Int
        let compSize: Int
        let uncompSize: Int
        let localOffset: Int
    }

    private static func find(_ data: Data, name wanted: String) -> Entry? {
        let limit = min(data.count, 65557)
        var cursor = data.count - 22
        let floor = data.count - limit
        while cursor >= floor {
            if data[cursor] == 0x50 && data[cursor + 1] == 0x4b && data[cursor + 2] == 0x05 && data[cursor + 3] == 0x06 {
                let count = le16(data, cursor + 10)
                let offset = le32(data, cursor + 16)
                if offset < 0 || offset >= data.count { return nil }
                return walk(data, offset: offset, count: count, name: wanted)
            }
            cursor -= 1
            if cursor < 0 { break }
        }
        return nil
    }

    private static func walk(_ data: Data, offset: Int, count: Int, name wanted: String) -> Entry? {
        var cursor = offset
        for _ in 0..<count {
            if cursor + 46 > data.count { return nil }
            if le32(data, cursor) != 0x02014b50 { return nil }
            let flags = le16(data, cursor + 8)
            let method = le16(data, cursor + 10)
            let compSize = le32(data, cursor + 20)
            let uncompSize = le32(data, cursor + 24)
            let nameLen = le16(data, cursor + 28)
            let extraLen = le16(data, cursor + 30)
            let commentLen = le16(data, cursor + 32)
            let local = le32(data, cursor + 42)
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            if nameEnd > data.count { return nil }
            let name = String(data: data.subdata(in: nameStart..<nameEnd), encoding: .utf8) ?? ""
            if name == wanted && (flags & 1) == 0 {
                return Entry(method: method, compSize: compSize, uncompSize: uncompSize, localOffset: local)
            }
            cursor = nameEnd + extraLen + commentLen
        }
        return nil
    }

    private static func bytes(_ data: Data, _ entry: Entry) throws -> Data {
        if entry.localOffset < 0 || entry.localOffset + 30 > data.count { throw SdbError("config.xml не читается") }
        if le32(data, entry.localOffset) != 0x04034b50 { throw SdbError("config.xml не читается") }
        let nameLen = le16(data, entry.localOffset + 26)
        let extraLen = le16(data, entry.localOffset + 28)
        let start = entry.localOffset + 30 + nameLen + extraLen
        let end = start + entry.compSize
        if start < 0 || end > data.count { throw SdbError("config.xml не читается") }
        let compressed = data.subdata(in: start..<end)
        if entry.method == 0 { return compressed }
        if entry.method != 8 { throw SdbError("config.xml не читается") }
        var output = Data(count: entry.uncompSize)
        let code: Int32 = output.withUnsafeMutableBytes { destination in
            compressed.withUnsafeBytes { source in
                guard let src = source.bindMemory(to: UInt8.self).baseAddress,
                      let dst = destination.bindMemory(to: UInt8.self).baseAddress else { return -1 }
                var produced = UInt(entry.uncompSize)
                return mk_inflate_raw(src, UInt(compressed.count), dst, &produced)
            }
        }
        if code != 0 { throw SdbError("config.xml не читается") }
        return output
    }

    private static func le16(_ data: Data, _ offset: Int) -> Int {
        Int(data[offset]) | (Int(data[offset + 1]) << 8)
    }

    private static func le32(_ data: Data, _ offset: Int) -> Int {
        Int(data[offset]) |
            (Int(data[offset + 1]) << 8) |
            (Int(data[offset + 2]) << 16) |
            (Int(data[offset + 3]) << 24)
    }
}
