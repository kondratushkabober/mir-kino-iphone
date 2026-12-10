import Foundation
import Darwin

/// Minimal Samsung developer-bridge client: connect, shell, and file push.
/// The TV must be in Developer Mode and list this phone as Host PC IP.
final class SdbClient {
    static let cnxn: UInt32 = 0x4e584e43
    static let openCmd: UInt32 = 0x4e45504f
    static let okay: UInt32 = 0x59414b4f
    static let closeCmd: UInt32 = 0x45534c43
    static let writeCmd: UInt32 = 0x45545257
    static let auth: UInt32 = 0x48545541

    let host: String
    let port: UInt16
    private var fd: Int32 = -1
    private var nextLocal: UInt32 = 1
    private var inbox = Data()

    init(host: String, port: UInt16 = 26101) {
        self.host = host
        self.port = port
    }

    deinit { close() }

    func connect(timeout: Int = 8) throws {
        close()
        fd = try Lan.connect(host: host, port: port, timeoutMs: timeout * 1000)
        setTimeout(timeout)
        var one: Int32 = 1
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
        var banner = Data("host::".utf8)
        banner.append(0)
        try send(Self.cnxn, 0x01000000, 256 * 1024, banner)
        let reply = try readPacket()
        if reply.command == Self.auth {
            throw SdbError("Телевизор запросил ключ. В Host PC IP должен быть адрес этого телефона, затем перезагрузите телевизор.")
        }
        if reply.command != Self.cnxn {
            throw SdbError("Телевизор ответил не так, как ждёт установщик.")
        }
    }

    func shell(_ command: String, timeout: Int = 20) throws -> String {
        setTimeout(timeout)
        let local = nextLocal
        nextLocal += 1
        var payload = Data("shell:\(command)".utf8)
        payload.append(0)
        try send(Self.openCmd, local, 0, payload)
        let opened = try readPacket()
        if opened.command == Self.closeCmd { return "closed" }
        if opened.command != Self.okay { throw SdbError("Команда не открылась.") }
        let remote = opened.arg0
        var text = Data()
        while true {
            let message: Packet
            do {
                message = try readPacket()
            } catch let error as SdbError where error.timeout {
                break
            }
            if message.command == Self.writeCmd {
                text.append(message.data)
                try send(Self.okay, local, remote, Data())
            } else if message.command == Self.closeCmd {
                break
            } else if message.command == Self.okay {
                continue
            } else {
                break
            }
        }
        try? send(Self.closeCmd, local, remote, Data())
        return String(data: text, encoding: .utf8) ?? ""
    }

    func push(file: URL, remotePath: String, onProgress: (Int64, Int64) -> Void) throws {
        setTimeout(20)
        let local = nextLocal
        nextLocal += 1
        var sync = Data("sync:".utf8)
        sync.append(0)
        try send(Self.openCmd, local, 0, sync)
        let opened = try readPacket()
        if opened.command != Self.okay { throw SdbError("Телевизор не принял файл.") }
        let remote = opened.arg0
        let spec = Data("\(remotePath),33206".utf8)
        try writeSync(local, remote, "SEND", UInt32(spec.count), spec)
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let total = Int64((try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0)
        var sent: Int64 = 0
        while true {
            let chunk = try handle.read(upToCount: 64 * 1024) ?? Data()
            if chunk.isEmpty { break }
            try writeSync(local, remote, "DATA", UInt32(chunk.count), chunk)
            sent += Int64(chunk.count)
            onProgress(sent, total)
        }
        let mtime = UInt32(Date().timeIntervalSince1970)
        try writeSync(local, remote, "DONE", mtime, Data())
        let status = try readSync(local, remote)
        if status != "OKAY" {
            throw SdbError(status.isEmpty ? "Телевизор не принял файл." : status)
        }
        try writeSync(local, remote, "QUIT", 0, Data())
        drain(local, remote)
    }

    func close() {
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
        inbox.removeAll()
    }

    private func writeSync(_ local: UInt32, _ remote: UInt32, _ id: String, _ field: UInt32, _ payload: Data) throws {
        var body = Data(id.utf8)
        if body.count != 4 { throw SdbError("Сбой передачи файла.") }
        body.append(UInt8(field & 0xff))
        body.append(UInt8((field >> 8) & 0xff))
        body.append(UInt8((field >> 16) & 0xff))
        body.append(UInt8((field >> 24) & 0xff))
        body.append(payload)
        try send(Self.writeCmd, local, remote, body)
        try waitAck(local, remote)
    }

    private func readSync(_ local: UInt32, _ remote: UInt32) throws -> String {
        guard let head = try take(8, local, remote) else { return "" }
        let id = String(data: head.prefix(4), encoding: .ascii) ?? ""
        let len = Int(head[4]) | (Int(head[5]) << 8) | (Int(head[6]) << 16) | (Int(head[7]) << 24)
        if id == "FAIL" && len > 0 {
            guard let message = try take(len, local, remote) else { return "FAIL" }
            return String(data: message, encoding: .utf8) ?? "FAIL"
        }
        if len > 0 { _ = try take(len, local, remote) }
        return id
    }

    private func drain(_ local: UInt32, _ remote: UInt32) {
        setTimeout(1)
        while true {
            guard let message = try? readPacket() else { return }
            if message.command == Self.writeCmd {
                try? send(Self.okay, local, remote, Data())
            } else {
                return
            }
        }
    }

    private func waitAck(_ local: UInt32, _ remote: UInt32) throws {
        while true {
            let message = try readPacket()
            if message.command == Self.okay { return }
            if message.command == Self.writeCmd {
                inbox.append(message.data)
                try send(Self.okay, local, message.arg0 != 0 ? message.arg0 : remote, Data())
            } else if message.command == Self.closeCmd {
                throw SdbError("Телевизор закрыл соединение во время передачи.")
            } else {
                throw SdbError("Сбой передачи файла.")
            }
        }
    }

    private func take(_ count: Int, _ local: UInt32, _ remote: UInt32) throws -> Data? {
        if count < 0 || count > 1024 * 1024 { return nil }
        while inbox.count < count {
            let message: Packet
            do {
                message = try readPacket()
            } catch let error as SdbError where error.timeout {
                return nil
            }
            if message.command == Self.writeCmd {
                inbox.append(message.data)
                try send(Self.okay, local, message.arg0 != 0 ? message.arg0 : remote, Data())
            } else if message.command == Self.closeCmd {
                return nil
            } else if message.command == Self.okay {
                continue
            } else {
                return nil
            }
        }
        let out = inbox.prefix(count)
        inbox.removeFirst(count)
        return Data(out)
    }

    private func send(_ command: UInt32, _ arg0: UInt32, _ arg1: UInt32, _ data: Data) throws {
        if fd < 0 { throw SdbError("Нет соединения с телевизором.") }
        var header = Data()
        append(&header, command)
        append(&header, arg0)
        append(&header, arg1)
        append(&header, UInt32(data.count))
        append(&header, checksum(data))
        append(&header, command ^ 0xffffffff)
        try writeAll(header)
        if !data.isEmpty { try writeAll(data) }
    }

    private func readPacket() throws -> Packet {
        let header = try readFully(24)
        let command = u32(header, 0)
        let arg0 = u32(header, 4)
        let arg1 = u32(header, 8)
        let len = u32(header, 12)
        let sum = u32(header, 16)
        let magic = u32(header, 20)
        if magic != (command ^ 0xffffffff) {
            throw SdbError("Телевизор ответил не так, как ждёт установщик.")
        }
        if len > 8 * 1024 * 1024 {
            throw SdbError("Слишком большой ответ телевизора.")
        }
        let data = len == 0 ? Data() : try readFully(Int(len))
        if sum != checksum(data) {
            throw SdbError("Телевизор ответил не так, как ждёт установщик.")
        }
        return Packet(command: command, arg0: arg0, arg1: arg1, data: data)
    }

    private func readFully(_ count: Int) throws -> Data {
        if fd < 0 { throw SdbError("Нет соединения с телевизором.") }
        var data = Data()
        data.reserveCapacity(count)
        var buffer = [UInt8](repeating: 0, count: 8192)
        while data.count < count {
            let need = min(buffer.count, count - data.count)
            let got = Darwin.read(fd, &buffer, need)
            if got == 0 { throw SdbError("Телевизор закрыл соединение.") }
            if got < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK { throw SdbError("Телевизор не ответил.", timeout: true) }
                throw SdbError("Телевизор закрыл соединение.")
            }
            data.append(buffer, count: got)
        }
        return data
    }

    private func writeAll(_ data: Data) throws {
        var offset = 0
        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            while offset < data.count {
                let got = Darwin.write(fd, base.advanced(by: offset), data.count - offset)
                if got < 0 {
                    if errno == EAGAIN || errno == EWOULDBLOCK { throw SdbError("Телевизор не ответил.", timeout: true) }
                    throw SdbError("Телевизор закрыл соединение.")
                }
                if got == 0 { throw SdbError("Телевизор закрыл соединение.") }
                offset += got
            }
        }
    }

    private func setTimeout(_ seconds: Int) {
        var tv = timeval(tv_sec: seconds, tv_usec: seconds == 1 ? 500000 : 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, size)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, size)
    }

    private func append(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
        data.append(UInt8((value >> 16) & 0xff))
        data.append(UInt8((value >> 24) & 0xff))
    }

    private func u32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset]) |
            (UInt32(data[offset + 1]) << 8) |
            (UInt32(data[offset + 2]) << 16) |
            (UInt32(data[offset + 3]) << 24)
    }

    private func checksum(_ data: Data) -> UInt32 {
        var sum: UInt32 = 0
        for byte in data { sum = sum &+ UInt32(byte) }
        return sum
    }

    private struct Packet {
        let command: UInt32
        let arg0: UInt32
        let arg1: UInt32
        let data: Data
    }
}
