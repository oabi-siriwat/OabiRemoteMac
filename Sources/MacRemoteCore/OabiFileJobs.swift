import Foundation
import RemoteProtocol

public struct OabiFileStatus: Equatable, Identifiable, Sendable {
    public enum Phase: Equatable, Sendable { case prepare, reserve, ask, upload, sent, prompt, ready, download }
    public let id: String
    public var phase: Phase
    public var name = ""
    public var size = 0
    public var progress: Int?

    public var label: String {
        switch phase {
        case .prepare: OabiText.get("file_preparing")
        case .reserve, .ask: OabiText.get("file_wait_accept")
        case .upload: OabiText.get("file_sending", name, progress ?? 0)
        case .sent: OabiText.get("file_wait_finish")
        case .prompt: OabiText.get("file_prompt_pending")
        case .ready: OabiText.get("file_wait_start")
        case .download: OabiText.get("file_receiving", name, progress ?? 0)
        }
    }
}

extension Dictionary where Key == String, Value == JSONValue {
    func string(_ name: String) -> String? {
        if case let .string(value) = self[name] { return value }
        return nil
    }

    func integer(_ name: String) -> Int? {
        if case let .number(value) = self[name] { return Int(exactly: value) }
        return nil
    }

    func bool(_ name: String) -> Bool? {
        if case let .bool(value) = self[name] { return value }
        return nil
    }
}

@MainActor
final class OabiFileJobs {
    private struct Reservation: Equatable {
        let id: String
        let node: String
    }

    private struct Job {
        var status: OabiFileStatus
        let outgoing: Bool
        var peer: Int?
        var target = ""
        var advertised = false
        var source: URL?
        var ticket: FileTicket?
    }

    private let node = OabiFileJobs.identifier()
    private let transfer: OabiFileTransfer
    private let send: (RemoteMessage) -> Void
    private let allowed: () -> Bool
    private let changed: (OabiFileStatus?) -> Void
    private let notice: (String) -> Void
    private var remoteBusy: [Int: Reservation] = [:]
    private var job: Job?
    private var worker: Task<Void, Never>?
    private var deadline: Task<Void, Never>?

    init(secret: String, send: @escaping (RemoteMessage) -> Void, allowed: @escaping () -> Bool,
         changed: @escaping (OabiFileStatus?) -> Void, notice: @escaping (String) -> Void) {
        self.transfer = OabiFileTransfer(secret: secret)
        self.send = send
        self.allowed = allowed
        self.changed = changed
        self.notice = notice
    }

    func available() -> Bool {
        guard allowed() else { tell("files_unavailable"); return false }
        guard job == nil, remoteBusy.isEmpty else { tell("file_busy"); return false }
        return true
    }

    func choose(_ source: URL) {
        guard available() else { return }
        let id = Self.identifier()
        job = Job(status: .init(id: id, phase: .prepare), outgoing: true, source: source)
        publish()
        worker = Task.detached { [weak self] in
            let result = Result { try Self.prepare(source) }
            await self?.prepared(id, result: result)
        }
    }

    private nonisolated static func prepare(_ source: URL) throws -> Int {
        try Task.checkCancellation()
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size >= 0 else {
            throw FileFailure(code: "open_failed")
        }
        guard size <= OabiCrypto.maxFileSize else { throw FileFailure(code: "too_big") }
        return size
    }

    private func prepared(_ id: String, result: Result<Int, Error>) {
        guard let item = job, item.status.id == id, let source = item.source else { return }
        switch result {
        case let .failure(error):
            finish((error as? FileFailure)?.message(fallback: "file_open_failed") ?? "file_open_failed")
        case let .success(size):
            guard allowed() else { finish("files_unavailable"); return }
            guard remoteBusy.isEmpty else { finish("file_busy"); return }
            job?.status.name = safeFileName(source.lastPathComponent)
            job?.status.size = size
            job?.status.phase = .reserve
            job?.advertised = true
            send(.oabi(.transferBusy, ["busy": .bool(true), "reservation": .string(id), "node": .string(node)]))
            publish()
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, let self, self.job?.status.id == id, self.job?.status.phase == .reserve else { return }
                self.finish("file_no_response")
            }
        }
    }

    func receive(_ type: OabiMessageType, peer: Int, fields: [String: JSONValue]) {
        switch type {
        case .transferBusy: busy(peer, fields)
        case .fileOffer: offer(peer, fields)
        case .fileReply: reply(peer, fields)
        case .fileReady: ready(peer, fields)
        case .privacy: break
        }
    }

    private func busy(_ peer: Int, _ fields: [String: JSONValue]) {
        guard let active = fields.bool("busy"), let sender = fields.string("node"), Self.isIdentifier(sender) else { return }
        if let ack = fields.string("ack") {
            guard let item = job, item.status.phase == .reserve, item.status.id == ack,
                  fields.string("target") == node, allowed() else { return }
            deadline?.cancel()
            job?.peer = peer
            job?.target = sender
            job?.status.phase = .ask
            send(.oabi(.fileOffer, ["name": .string(item.status.name), "size": .number(Double(item.status.size)),
                                   "reservation": .string(ack), "target": .string(sender)]))
            publish()
            tell("file_wait_accept")
            return
        }
        guard let reservation = fields.string("reservation"), Self.isIdentifier(reservation) else { return }
        let incoming = Reservation(id: reservation, node: sender)
        if !active {
            if remoteBusy[peer] == incoming { remoteBusy.removeValue(forKey: peer) }
            if let item = job, !item.outgoing, item.peer == peer, item.status.id == reservation {
                finish("file_peer_stopped", abort: true)
            }
            return
        }
        remoteBusy[peer] = incoming
        if let item = job, item.status.phase == .prepare ||
            (item.status.phase == .reserve && reservation < item.status.id) {
            finish("file_busy", abort: true)
        }
        if job == nil {
            send(.oabi(.transferBusy, ["busy": .bool(false), "node": .string(node),
                                       "ack": .string(reservation), "target": .string(sender)]))
        }
    }

    private func offer(_ peer: Int, _ fields: [String: JSONValue]) {
        guard fields.string("target") == node, let busy = remoteBusy[peer],
              fields.string("reservation") == busy.id,
              let name = fields.string("name"), (1...1024).contains(name.utf16.count),
              let size = fields.integer("size"), (0...OabiCrypto.maxFileSize).contains(size) else { return }
        let incoming = Job(status: .init(id: busy.id, phase: .prompt, name: safeFileName(name), size: size),
                           outgoing: false, peer: peer, target: busy.node)
        guard allowed(), job == nil else { respond(incoming, "declined"); return }
        job = incoming
        publish()
    }

    func answer(id: String, accepted: Bool) {
        guard let item = job, item.status.id == id, item.status.phase == .prompt else { return }
        if accepted && allowed() {
            job?.status.phase = .ready
            respond(item, "accepted")
            publish()
        } else {
            respond(item, "declined")
            finish()
        }
    }

    private func reply(_ peer: Int, _ fields: [String: JSONValue]) {
        guard let item = matching(peer, fields), item.outgoing else { return }
        let result = fields.string("result")
        if item.status.phase == .ask {
            if result == "accepted", allowed() { upload(item) }
            if result == "declined" { finish("file_declined") }
            return
        }
        guard item.status.phase == .upload || item.status.phase == .sent else { return }
        switch result {
        case "done":
            job?.ticket = nil
            finish("file_done")
        case "failed": finish("file_peer_failed", abort: true)
        case "cancelled": finish("file_peer_stopped", abort: true)
        default: break
        }
    }

    private func upload(_ item: Job) {
        guard let source = item.source else { return }
        let id = item.status.id
        let size = item.status.size
        let transfer = self.transfer
        job?.status.phase = .upload
        job?.status.progress = 0
        publish()
        worker = Task.detached { [weak self] in
            do {
                // Finish reading the ticket even if the UI cancels, so it can be deleted.
                let reservation = Task.detached { try await transfer.reserve(size: size) }
                let ticket = try await reservation.value
                let offer = FileOffer(ticket: ticket)
                guard !Task.isCancelled, await self?.keep(id, ticket: ticket, offer: offer) == true else {
                    await transfer.delete(id: ticket.id, token: ticket.up)
                    return
                }
                try await transfer.upload(source: source, size: size, ticket: ticket, offer: offer) { [weak self] bytes in
                    await self?.progress(id, bytes)
                }
                await self?.uploaded(id)
            } catch {
                await self?.uploadFailed(id, error: error)
            }
        }
    }

    private func keep(_ id: String, ticket: FileTicket, offer: FileOffer) -> Bool {
        guard let item = job, item.status.id == id, item.status.phase == .upload else { return false }
        job?.ticket = ticket
        send(.oabi(.fileReady, ["id": .string(offer.id), "down": .string(offer.down),
                                "salt": .string(offer.salt.hex), "nonce": .string(offer.nonce.hex),
                                "reservation": .string(id), "target": .string(item.target)]))
        return true
    }

    private func uploaded(_ id: String) {
        guard job?.status.id == id else { return }
        job?.status.phase = .sent
        job?.status.progress = 100
        publish()
        tell("file_wait_finish")
    }

    private func uploadFailed(_ id: String, error: Error) {
        guard job?.status.id == id else { return }
        finish((error as? FileFailure)?.message(fallback: "file_send_failed") ?? "file_send_failed", abort: true)
    }

    private func ready(_ peer: Int, _ fields: [String: JSONValue]) {
        guard let item = matching(peer, fields), !item.outgoing, item.status.phase == .ready, allowed() else { return }
        guard let offer = FileOffer(id: fields.string("id") ?? "", down: fields.string("down") ?? "",
                                    salt: fields.string("salt") ?? "", nonce: fields.string("nonce") ?? "") else {
            respond(item, "failed")
            finish("file_receive_failed")
            return
        }
        let status = item.status
        let transfer = self.transfer
        job?.status.phase = .download
        job?.status.progress = 0
        publish()
        worker = Task.detached { [weak self] in
            let saved = try? await transfer.download(name: status.name, size: status.size, offer: offer) { [weak self] bytes in
                await self?.progress(status.id, bytes)
            }
            await self?.downloaded(status.id, name: saved)
            Task.detached { await transfer.delete(id: offer.id, token: offer.down) }
        }
    }

    private func downloaded(_ id: String, name: String?) {
        guard let item = job, item.status.id == id else { return }
        respond(item, name == nil ? "failed" : "done")
        finish(name == nil ? "file_receive_failed" : nil)
        if let name { notice(OabiText.get("file_saved", name)) }
    }

    func cancel(id: String) {
        if job?.status.id == id { stop("file_cancelled") }
    }

    func privacyLost() { stop("files_unavailable") }

    private func stop(_ reason: String) {
        guard let item = job else { return }
        if !item.outgoing { respond(item, item.status.phase == .prompt ? "declined" : "cancelled") }
        finish(reason, abort: true)
    }

    func peerLeft(_ peer: Int) {
        remoteBusy.removeValue(forKey: peer)
        if job?.peer == peer { finish("file_cancelled", abort: true) }
    }

    func close() {
        finish(abort: true)
        remoteBusy.removeAll()
    }

    private func matching(_ peer: Int, _ fields: [String: JSONValue]) -> Job? {
        guard let job, job.peer == peer, fields.string("target") == node,
              fields.string("reservation") == job.status.id else { return nil }
        return job
    }

    private func finish(_ reason: String? = nil, abort: Bool = false) {
        guard let item = job else { return }
        job = nil
        deadline?.cancel()
        deadline = nil
        if abort {
            worker?.cancel()
            if let ticket = item.ticket {
                let transfer = self.transfer
                Task.detached { await transfer.delete(id: ticket.id, token: ticket.up) }
            }
        }
        worker = nil
        if item.advertised {
            send(.oabi(.transferBusy, ["busy": .bool(false), "reservation": .string(item.status.id), "node": .string(node)]))
        }
        publish()
        if let reason { tell(reason) }
    }

    private func respond(_ item: Job, _ result: String) {
        send(.oabi(.fileReply, ["result": .string(result), "reservation": .string(item.status.id), "target": .string(item.target)]))
    }

    private func progress(_ id: String, _ bytes: Int) {
        guard let item = job, item.status.id == id else { return }
        let percent = item.status.size == 0 ? 100 : bytes * 100 / item.status.size
        if job?.status.progress != percent {
            job?.status.progress = percent
            publish()
        }
    }

    private func publish() { changed(job?.status) }
    private func tell(_ key: String) { notice(OabiText.get(key)) }
    private static func identifier() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
    private static func isIdentifier(_ value: String) -> Bool {
        value == value.lowercased() && Data(hex: value, count: 16) != nil
    }
}
