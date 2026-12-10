import Foundation

enum StoreInstall {
    static let packageURLs = [
        "https://store.mir-kino.top/dl/tizen",
        "http://138.16.141.10/dl/tizen"
    ]
    static let fallbackId = "MoonfinApp.moonfin"

    static func download(to dest: URL, onProgress: @escaping (Int64, Int64) -> Void) throws {
        try? FileManager.default.removeItem(at: dest)
        for (index, item) in packageURLs.enumerated() {
            guard let url = URL(string: item) else { continue }
            do {
                try downloadOne(url, to: dest, onProgress: onProgress)
                let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? 0
                if size < 1024 {
                    try? FileManager.default.removeItem(at: dest)
                    throw SdbError("Скачанный пакет пустой.")
                }
                return
            } catch let error as SdbError {
                try? FileManager.default.removeItem(at: dest)
                if index == packageURLs.count - 1 { throw error }
            } catch {
                try? FileManager.default.removeItem(at: dest)
                if index == packageURLs.count - 1 {
                    throw SdbError("Магазин не отдал пакет.")
                }
            }
        }
        throw SdbError("Магазин не отдал пакет.")
    }

    static func applicationId(wgt: URL) -> String {
        guard let xml = try? ZipRead.text(in: wgt, named: "config.xml"),
              let regex = try? NSRegularExpression(pattern: "tizen:application[^>]*\\bid=\"([^\"]+)\"") else {
            return fallbackId
        }
        let range = NSRange(xml.startIndex..., in: xml)
        guard let match = regex.firstMatch(in: xml, range: range),
              match.numberOfRanges > 1,
              let idRange = Range(match.range(at: 1), in: xml) else { return fallbackId }
        let id = String(xml[idRange])
        return id.isEmpty ? fallbackId : id
    }

    static func install(tvIp: String, wgt: URL, onLine: (String) -> Void) throws {
        let appId = safeAppId(applicationId(wgt: wgt))
        onLine("Пакет \(appId)")
        let sdb = SdbClient(host: tvIp)
        defer { sdb.close() }
        try sdb.connect()
        onLine("Телевизор ответил.")
        let cap = (try? sdb.shell("0 capability")) ?? ""
        let tool = firstMatch("sdk_toolpath:(\\S+)", in: cap) ?? "/home/owner/share/tmp/sdk_tools"
        let duid = ((try? sdb.shell("0 getduid")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !duid.isEmpty && duid.lowercased() != "closed" { onLine("DUID \(duid)") }
        let remote = safeRemote(tool)
        onLine("Передаём пакет…")
        var bucket = -1
        try sdb.push(file: wgt, remotePath: remote) { sent, total in
            if total <= 0 { return }
            let step = Int((sent * 10) / total)
            if step != bucket {
                bucket = step
                onLine("Передано \((sent * 100) / total)%")
            }
        }
        onLine("Ставим…")
        let reply = try sdb.shell("0 vd_appinstall \(appId) \(remote)")
        onLine(explain(reply))
        if !success(reply) { throw SdbError(explain(reply)) }
    }

    static func probe(tvIp: String, onLine: (String) -> Void) throws {
        let sdb = SdbClient(host: tvIp)
        defer { sdb.close() }
        try sdb.connect()
        onLine("Телевизор ответил.")
        let cap = ((try? sdb.shell("0 capability")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let duid = ((try? sdb.shell("0 getduid")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !duid.isEmpty && duid.lowercased() != "closed" { onLine("DUID \(duid)") }
        if cap.contains("sdk_toolpath:") {
            onLine("Телевизор готов принять пакет.")
        } else if cap.lowercased() == "closed" || duid.lowercased() == "closed" {
            onLine("Связь есть. Служебные команды телевизор закрыл. Установку всё равно можно пробовать.")
        }
    }

    static func uninstall(tvIp: String, appId: String, onLine: (String) -> Void) throws {
        let id = safeAppId(appId)
        onLine("Удаляем \(id)")
        let sdb = SdbClient(host: tvIp)
        defer { sdb.close() }
        try sdb.connect()
        let reply = try sdb.shell("0 vd_appuninstall \(id)")
        onLine(explain(reply))
        if !success(reply) { throw SdbError(explain(reply)) }
    }

    static func safeAppId(_ id: String) -> String {
        if id.range(of: "^[A-Za-z0-9._-]{1,80}$", options: .regularExpression) != nil { return id }
        return fallbackId
    }

    static func safeRemote(_ tool: String) -> String {
        var remote = tool.trimmingCharacters(in: .whitespacesAndNewlines)
        while remote.hasSuffix("/") { remote.removeLast() }
        remote += "/mir-kino.wgt"
        if remote.range(of: "^/[A-Za-z0-9._/-]{1,180}$", options: .regularExpression) != nil {
            return remote
        }
        return "/home/owner/share/tmp/sdk_tools/mir-kino.wgt"
    }

    static func success(_ reply: String) -> Bool {
        let low = reply.lowercased()
        if low.contains("fail") || low.contains("error") || low.contains("not permitted") { return false }
        return low.contains("install completed") || low.contains("successfully") || low.contains("install_percent:100")
    }

    static func explain(_ reply: String) -> String {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = text.isEmpty ? "Телевизор не прислал результат." : text
        let low = shown.lowercased()
        var hint = ""
        if low.contains("certificate") || low.contains("signature") {
            hint = "Пакет не подписан для этого телевизора."
        } else if low.contains("closed") {
            hint = "Телевизор закрыл соединение. Проверьте Host PC IP и перезагрузите его."
        }
        if hint.isEmpty { return shown }
        return hint + " " + shown
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let found = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[found])
    }

    private static func downloadOne(_ url: URL, to dest: URL, onProgress: @escaping (Int64, Int64) -> Void) throws {
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let handle = try FileHandle(forWritingTo: dest)
        let grab = PackageGrab(file: handle, onProgress: onProgress)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 120
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config, delegate: grab, delegateQueue: nil)
        let task = session.dataTask(with: url)
        task.resume()
        grab.done.wait()
        try? handle.close()
        session.finishTasksAndInvalidate()
        if let error = grab.failed { throw error }
    }
}

private final class PackageGrab: NSObject, URLSessionDataDelegate {
    let file: FileHandle
    let onProgress: (Int64, Int64) -> Void
    let done = DispatchSemaphore(value: 0)
    var expected: Int64 = -1
    var got: Int64 = 0
    var failed: Error?

    init(file: FileHandle, onProgress: @escaping (Int64, Int64) -> Void) {
        self.file = file
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            failed = SdbError("Магазин не отдал пакет (\(http.statusCode)).")
            completionHandler(.cancel)
            return
        }
        expected = response.expectedContentLength
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            try file.write(contentsOf: data)
        } catch {
            failed = SdbError("Не удалось сохранить пакет.")
            return
        }
        got += Int64(data.count)
        onProgress(got, expected)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if failed == nil, let error = error {
            let code = (error as NSError).code
            if code != NSURLErrorCancelled { failed = error }
        }
        done.signal()
    }
}
