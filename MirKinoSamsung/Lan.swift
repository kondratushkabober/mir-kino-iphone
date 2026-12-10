import Foundation
import Darwin

enum Lan {
    static func localIpv4() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(first) }
        var best: String?
        var bestRank = -1
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let item = cursor {
            let flags = Int32(item.pointee.ifa_flags)
            let address = item.pointee.ifa_addr
            if address != nil && (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0 && address!.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let length = socklen_t(address!.pointee.sa_len)
                if getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let score = rank(ip)
                    if score > bestRank {
                        bestRank = score
                        best = ip
                    }
                }
            }
            cursor = item.pointee.ifa_next
        }
        return best
    }

    static func rank(_ ip: String) -> Int {
        let parts = ip.split(separator: ".")
        if parts.count != 4 { return 0 }
        var nums = [Int]()
        for part in parts {
            guard let number = Int(part), number >= 0, number <= 255 else { return 0 }
            nums.append(number)
        }
        let a = nums[0]
        let b = nums[1]
        if a == 192 && b == 168 { return 3 }
        if a == 10 { return 2 }
        if a == 172 && b >= 16 && b <= 31 { return 1 }
        return 0
    }

    static func scan(local: String, onProgress: @escaping (Int, Int) -> Void, onFound: @escaping (String) -> Void) {
        if rank(local) < 1 { return }
        let pieces = local.split(separator: ".")
        if pieces.count != 4 { return }
        let prefix = "\(pieces[0]).\(pieces[1]).\(pieces[2])."
        let total = 254
        let stop = Flag()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 32
        let group = DispatchGroup()
        let progressLock = NSLock()
        var done = 0
        for host in 1...254 {
            let ip = prefix + String(host)
            group.enter()
            queue.addOperation {
                defer {
                    progressLock.lock()
                    done += 1
                    let current = done
                    progressLock.unlock()
                    onProgress(current, total)
                    group.leave()
                }
                if stop.value || ip == local { return }
                if portOpen(ip, 26101, timeoutMs: 400) && !stop.value {
                    onFound(ip)
                }
            }
        }
        _ = group.wait(timeout: .now() + 45)
        stop.set(true)
        queue.cancelAllOperations()
        _ = group.wait(timeout: .now() + 2)
    }

    static func connect(host: String, port: UInt16, timeoutMs: Int) throws -> Int32 {
        if rank(host) < 1 {
            throw SdbError("Нужен адрес телевизора из домашней сети.")
        }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        if fd < 0 { throw SdbError("Телевизор не ответил.") }
        var alive = true
        defer {
            if alive { Darwin.close(fd) }
        }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        if inet_pton(AF_INET, host, &address.sin_addr) != 1 {
            throw SdbError("Нужен адрес телевизора из домашней сети.")
        }
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sock in
                Darwin.connect(fd, sock, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if connected != 0 && errno != EINPROGRESS {
            throw SdbError("Телевизор не ответил.")
        }
        if connected != 0 {
            var polled = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let wait = poll(&polled, 1, Int32(timeoutMs))
            if wait <= 0 { throw SdbError("Телевизор не ответил.") }
            var soerr: Int32 = 0
            var length = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &soerr, &length)
            if soerr != 0 { throw SdbError("Телевизор не ответил.") }
        }
        _ = fcntl(fd, F_SETFL, flags)
        alive = false
        return fd
    }

    private static func portOpen(_ host: String, _ port: UInt16, timeoutMs: Int) -> Bool {
        guard let fd = try? connect(host: host, port: port, timeoutMs: timeoutMs) else { return false }
        Darwin.close(fd)
        return true
    }

    private final class Flag {
        private let lock = NSLock()
        private var stored = false
        var value: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        func set(_ next: Bool) {
            lock.lock()
            stored = next
            lock.unlock()
        }
    }
}
