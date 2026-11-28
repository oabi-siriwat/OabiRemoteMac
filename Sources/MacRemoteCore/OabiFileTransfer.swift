import Darwin
import Foundation

struct FileTicket: Sendable {
    let id: String
    let up: String
    let down: String
    let chunk: Int
}

struct FileOffer: Sendable {
    let id: String
    let down: String
    let salt: Data
    let nonce: Data

    init?(id: String, down: String, salt: String, nonce: String) {
        guard Data(hex: id, count: 16) != nil, (1...4096).contains(down.utf16.count),
              salt == salt.lowercased(), nonce == nonce.lowercased(),
              let salt = Data(hex: salt, count: 16), let nonce = Data(hex: nonce, count: 8) else { return nil }
        self.id = id
        self.down = down
        self.salt = salt
        self.nonce = nonce
    }

    init(ticket: FileTicket) {
        id = ticket.id
        down = ticket.down
        salt = OabiCrypto.random(16)
        nonce = OabiCrypto.random(8)
    }
}

struct FileFailure: Error {
    let code: String
    var status: Int = 0
    var have: Int? = nil

    func message(fallback: String) -> String {
        switch code {
        case "too_big": "file_too_large"
        case "server_full": "file_server_full"
        case "too_many": "file_server_busy"
        default: fallback
        }
    }
}

func safeFileName(_ name: String) -> String {
    let base = name.components(separatedBy: CharacterSet(charactersIn: "/\\")).last ?? ""
    let trim = CharacterSet(charactersIn: " .")
    let forbidden = CharacterSet(charactersIn: "<>:\"|?*")
    let clean = base.unicodeScalars.filter { scalar in
        let category = scalar.properties.generalCategory
        return category != .control && category != .format && category != .surrogate && !forbidden.contains(scalar)
    }
    var untrimmed = ""
    clean.forEach { untrimmed.unicodeScalars.append($0) }
    let candidate = untrimmed.trimmingCharacters(in: trim)
    var bounded = ""
    var bytes = 0
    for scalar in candidate.unicodeScalars {
        let width = String(scalar).utf8.count
        if bytes + width > 240 { break }
        bounded.unicodeScalars.append(scalar)
        bytes += width
    }
    bounded = bounded.trimmingCharacters(in: trim)
    if bounded.isEmpty { return "file" }
    let stem = bounded.components(separatedBy: ".")[0].trimmingCharacters(in: .whitespaces)
    if stem.range(of: #"^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(COM|LPT)[1-9¹²³])$"#,
                  options: [.regularExpression, .caseInsensitive]) != nil {
        return "_" + bounded
    }
    return bounded
}

private final class TransferSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct OabiFileTransfer: Sendable {
    let secret: String

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration, delegate: TransferSessionDelegate(), delegateQueue: nil)
    }()

    private struct Reply: Decodable {
        var ok: Bool?
        var error: String?
        var id: String?
        var up: String?
        var down: String?
        var chunk: Int?
        var max: Int?
        var have: Int?
    }

    func reserve(size: Int) async throws -> FileTicket {
        let stored = OabiCrypto.storedSize(size)
        let reply = try await json("start", body: Data("name=file.bin&size=\(stored)".utf8), timeout: 15)
        guard let id = reply.id, Data(hex: id, count: 16) != nil,
              let up = reply.up, (1...4096).contains(up.utf16.count) else { throw FileFailure(code: "invalid_response") }
        guard let down = reply.down, (1...4096).contains(down.utf16.count),
              let chunk = reply.chunk, (1...OabiCrypto.chunkBytes).contains(chunk),
              let maximum = reply.max, (stored...OabiCrypto.maxFileSize + 65_536).contains(maximum) else {
            await delete(id: id, token: up)
            let tooBig = reply.max.map { $0 >= 0 && stored > $0 } ?? false
            throw FileFailure(code: tooBig ? "too_big" : "invalid_response")
        }
        return FileTicket(id: id, up: up, down: down, chunk: chunk)
    }

    func upload(source: URL, size: Int, ticket: FileTicket, offer: FileOffer,
                progress: @Sendable (Int) async -> Void) async throws {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let cipher = try FileCipher(key: secret, salt: offer.salt, prefix: offer.nonce)
        let expected = OabiCrypto.storedSize(size)
        let count = OabiCrypto.recordCount(size)
        var index = 0
        var record = Data()
        var used = 0
        var offset = 0
        while offset < expected {
            try Task.checkCancellation()
            let length = min(ticket.chunk, expected - offset)
            var block = Data()
            block.reserveCapacity(length)
            while block.count < length {
                if used == record.count {
                    let last = index == count - 1
                    let plain = try readExactly(input, count: OabiCrypto.plainSize(size, index: index))
                    if last, let extra = try input.read(upToCount: 1), !extra.isEmpty {
                        throw FileFailure(code: "file_changed")
                    }
                    record = try cipher.seal(index: index, last: last, plain: plain)
                    used = 0
                    index += 1
                }
                let take = min(record.count - used, length - block.count)
                block.append(record[used..<used + take])
                used += take
            }
            let base = offset
            let end = base + length
            var attempts = 0
            while offset < end {
                try Task.checkCancellation()
                do {
                    let reply = try await json("put", query: ["id": ticket.id, "up": ticket.up, "offset": String(offset)],
                                               body: Data(block.dropFirst(offset - base)), binary: true)
                    guard reply.have == end else { throw FileFailure(code: "invalid_response") }
                    offset = end
                } catch {
                    let failure = error as? FileFailure
                    let have = failure?.code == "offset" ? failure?.have : nil
                    if let have, have > offset, have <= end {
                        offset = have
                    } else {
                        try await retry(error, attempt: attempts, allowOffset: have == offset)
                        attempts += 1
                        continue
                    }
                }
                await progress(offset * size / expected)
            }
        }
        try Task.checkCancellation()
    }

    func download(name: String, size: Int, offer: FileOffer,
                  progress: @Sendable (Int) async -> Void) async throws -> String {
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let temporary = downloads.appendingPathComponent(".oabi-\(UUID().uuidString).part")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(S_IRUSR | S_IWUSR))
        guard descriptor >= 0 else { throw FileFailure(code: "storage") }
        let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer {
            try? output.close()
            try? FileManager.default.removeItem(at: temporary)
        }
        let cipher = try FileCipher(key: secret, salt: offer.salt, prefix: offer.nonce)
        let expected = OabiCrypto.storedSize(size)
        let count = OabiCrypto.recordCount(size)
        var index = 0
        var record = Data()
        var offset = 0
        var attempts = 0
        var lastData = ProcessInfo.processInfo.systemUptime
        while offset < expected {
            try Task.checkCancellation()
            let block: Data
            do {
                let (data, response) = try await request("read", query: ["id": offer.id, "down": offer.down,
                                                                         "offset": String(offset)])
                guard let length = response.value(forHTTPHeaderField: "Content-Length").flatMap(Int.init),
                      length == data.count, length <= OabiCrypto.chunkBytes, length <= expected - offset else {
                    throw FileFailure(code: "invalid_response")
                }
                block = data
            } catch {
                try await retry(error, attempt: attempts)
                attempts += 1
                continue
            }
            attempts = 0
            if block.isEmpty {
                if ProcessInfo.processInfo.systemUptime - lastData > 300 { throw FileFailure(code: "stalled") }
                try await Task.sleep(for: .milliseconds(300))
                continue
            }
            lastData = ProcessInfo.processInfo.systemUptime
            var position = 0
            while position < block.count && index < count {
                let length = OabiCrypto.plainSize(size, index: index) + OabiCrypto.tagBytes
                let take = min(length - record.count, block.count - position)
                record.append(block.dropFirst(position).prefix(take))
                position += take
                if record.count == length {
                    try output.write(contentsOf: cipher.open(index: index, last: index == count - 1, sealed: record))
                    record.removeAll(keepingCapacity: true)
                    index += 1
                }
            }
            guard position == block.count else { throw FileFailure(code: "invalid_response") }
            offset += position
            await progress(offset * size / expected)
        }
        guard index == count, record.isEmpty else { throw FileFailure(code: "invalid_response") }
        try output.close()
        try Task.checkCancellation()
        return try publish(temporary, name: safeFileName(name), in: downloads)
    }

    func delete(id: String, token: String) async {
        for attempt in 0..<3 {
            do {
                _ = try await json("del", query: ["id": id, "t": token], body: Data(), timeout: 5)
                return
            } catch {
                if attempt < 2 { try? await Task.sleep(for: .milliseconds(250 << attempt)) }
            }
        }
    }

    private func publish(_ temporary: URL, name: String, in directory: URL) throws -> String {
        let path = name as NSString
        let ext = path.pathExtension
        let stem = path.deletingPathExtension
        for index in 0...10_000 {
            try Task.checkCancellation()
            let suffix = " (\(index))"
            let keepExtension = !ext.isEmpty && ext.utf8.count + suffix.utf8.count <= 63
            var base = keepExtension ? stem : name
            let ending = keepExtension ? suffix + "." + ext : suffix
            while base.utf8.count + ending.utf8.count > 250 {
                base.unicodeScalars.removeLast()
            }
            let candidate = index == 0 ? name : base + ending
            let destination = directory.appendingPathComponent(candidate)
            if link(temporary.path, destination.path) == 0 { return candidate }
            if errno != EEXIST { throw FileFailure(code: "storage") }
        }
        throw FileFailure(code: "storage")
    }

    private func readExactly(_ input: FileHandle, count: Int) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let part = try input.read(upToCount: count - data.count), !part.isEmpty else {
                throw FileFailure(code: "file_changed")
            }
            data.append(part)
        }
        return data
    }

    private func json(_ action: String, query: [String: String] = [:], body: Data,
                      binary: Bool = false, timeout: TimeInterval = 120) async throws -> Reply {
        let (data, response) = try await request(action, query: query, body: body, binary: binary, timeout: timeout)
        guard data.count <= 65_536, let result = try? JSONDecoder().decode(Reply.self, from: data), result.ok == true else {
            throw FileFailure(code: "invalid_response", status: response.statusCode)
        }
        return result
    }

    private func request(_ action: String, query: [String: String], body: Data? = nil,
                         binary: Bool = false, timeout: TimeInterval = 120) async throws -> (Data, HTTPURLResponse) {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "oabi.net"
        url.path = "/oabiremote/transfer.php"
        url.queryItems = [URLQueryItem(name: "a", value: action)] +
            query.map { URLQueryItem(name: $0.key, value: $0.value) }
        // PHP treats '+' as a space in query parameters.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let endpoint = url.url else { throw FileFailure(code: "invalid_response") }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue(binary ? "application/octet-stream" : "application/x-www-form-urlencoded",
                             forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Self.session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw FileFailure(code: "invalid_response") }
        guard response.statusCode == 200 else {
            let result = data.count <= 65_536 ? try? JSONDecoder().decode(Reply.self, from: data) : nil
            throw FileFailure(code: result?.error ?? "http_error", status: response.statusCode, have: result?.have)
        }
        return (data, response)
    }

    private func retry(_ error: Error, attempt: Int, allowOffset: Bool = false) async throws {
        try Task.checkCancellation()
        if attempt >= 5 || ((error as? FileFailure).map { $0.status < 500 } == true && !allowOffset) { throw error }
        try await Task.sleep(for: .milliseconds(min(4000, 250 << attempt)))
    }
}
