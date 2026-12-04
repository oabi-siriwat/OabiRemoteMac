import CommonCrypto
import CryptoKit
import Foundation

public enum OabiPrivacy: String, CaseIterable, Sendable {
    case control, normal, mic, files, legacy

    public var allowsMic: Bool { self == .normal || self == .mic }
    public var allowsFiles: Bool { self == .normal || self == .files }
    public var choice: String { OabiText.get("privacy_\(rawValue)") }
    var label: String {
        switch self {
        case .normal, .mic, .files: OabiText.get("privacy_\(rawValue)_short")
        case .control, .legacy: choice
        }
    }

    /// The type in the connection report, worded as in the PC add-on 1.4 ("Connected with old Remote").
    var reportLabel: String {
        switch self {
        case .normal: OabiText.get("report_both")
        case .legacy: OabiText.get("report_legacy")
        default: label
        }
    }

    public func channel(key: String) throws -> String {
        if self == .legacy { return key }
        return "oabi-" + (try OabiCrypto.derive(key, salt: Data("oabi-remote-room-v1".utf8), rounds: 100_000)).hex
    }

    func combine(_ peers: [Self]) -> Self {
        guard !peers.isEmpty else { return .control }
        let mic = allowsMic && peers.allSatisfy(\.allowsMic)
        let files = allowsFiles && peers.allSatisfy(\.allowsFiles)
        if mic && files { return .normal }
        if mic { return .mic }
        return files ? .files : .control
    }
}

enum OabiCrypto {
    static let captureStream = "voice_controller_to_controlled"
    static let playbackStream = "voice_controlled_to_controller"
    static let tagBytes = 16
    static let maxFileSize = 734_003_200
    static let chunkBytes = 4_194_304
    static let recordBytes = 1_048_576 - tagBytes

    static func derive(_ key: String, salt: Data, rounds: UInt32) throws -> Data {
        // Only the added sentinel is excluded. The bytes otherwise reach CommonCrypto as entered.
        let password = Array(key.utf8CString)
        var output = Data(count: 32)
        let result = output.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) in
            salt.withUnsafeBytes { (saltBytes: UnsafeRawBufferPointer) in
                password.withUnsafeBufferPointer { bytes in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes.baseAddress, bytes.count - 1,
                                         saltBytes.bindMemory(to: UInt8.self).baseAddress, saltBytes.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                         destination.bindMemory(to: UInt8.self).baseAddress, destination.count)
                }
            }
        }
        guard result == kCCSuccess else { throw WireError.derivation }
        return output
    }

    static func random(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    static func voiceLabel(_ stream: String) -> Data { Data("oabi-remote-voice:\(stream)".utf8) }

    static func voiceKey(_ key: String, stream: String) throws -> Data {
        try derive(key, salt: voiceLabel(stream), rounds: 100_000)
    }

    static func fileKey(_ key: String, salt: Data) throws -> Data {
        try derive(key, salt: salt, rounds: 200_000)
    }

    static func recordCount(_ size: Int) -> Int { max(1, (size + recordBytes - 1) / recordBytes) }
    static func storedSize(_ size: Int) -> Int { size + tagBytes * recordCount(size) }
    static func plainSize(_ size: Int, index: Int) -> Int { min(recordBytes, size - index * recordBytes) }
}

enum WireError: Error { case derivation, malformed, unavailable }

extension Data {
    var hex: String { map { String(format: "%02x", Int($0)) }.joined() }

    init?(hex: String, count: Int) {
        let bytes = Array(hex.utf8)
        guard bytes.count == count * 2 else { return nil }
        self.init()
        for index in stride(from: 0, to: bytes.count, by: 2) {
            let pair = String(decoding: bytes[index...index + 1], as: UTF8.self)
            guard pair.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
                  let byte = UInt8(pair, radix: 16) else { return nil }
            append(byte)
        }
    }

    mutating func appendNetwork<T: FixedWidthInteger>(_ value: T) {
        var network = value.bigEndian
        Swift.withUnsafeBytes(of: &network) { append(contentsOf: $0) }
    }
}

private struct CipherBox {
    let key: SymmetricKey

    func seal(_ plain: Data, nonce: Data, aad: Data) throws -> Data {
        let box = try AES.GCM.seal(plain, using: key, nonce: AES.GCM.Nonce(data: nonce), authenticating: aad)
        return box.ciphertext + box.tag
    }

    func open(_ sealed: Data, nonce: Data, aad: Data) throws -> Data {
        guard sealed.count >= OabiCrypto.tagBytes else { throw WireError.malformed }
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce),
                                       ciphertext: sealed.dropLast(OabiCrypto.tagBytes),
                                       tag: sealed.suffix(OabiCrypto.tagBytes))
        return try AES.GCM.open(box, using: key, authenticating: aad)
    }
}

struct VoiceCipher {
    private let box: CipherBox
    private let label: Data
    private let prefix: Data

    init(key: String, stream: String, prefix: Data = OabiCrypto.random(4)) throws {
        guard prefix.count == 4 else { throw WireError.malformed }
        self.prefix = prefix
        label = OabiCrypto.voiceLabel(stream)
        box = CipherBox(key: SymmetricKey(data: try OabiCrypto.voiceKey(key, stream: stream)))
    }

    func seal(sequence: UInt64, packet: Data) throws -> Data {
        var nonce = prefix
        nonce.appendNetwork(sequence)
        return prefix + (try box.seal(packet, nonce: nonce, aad: label))
    }

    func open(sequence: UInt64, payload: Data) -> Data? {
        guard (21...1199).contains(payload.count) else { return nil }
        var nonce = Data(payload.prefix(4))
        nonce.appendNetwork(sequence)
        return try? box.open(Data(payload.dropFirst(4)), nonce: nonce, aad: label)
    }
}

struct FileCipher {
    private let box: CipherBox
    private let prefix: Data

    init(key: String, salt: Data, prefix: Data) throws {
        guard salt.count == 16, prefix.count == 8 else { throw WireError.malformed }
        self.prefix = prefix
        box = CipherBox(key: SymmetricKey(data: try OabiCrypto.fileKey(key, salt: salt)))
    }

    func seal(index: Int, last: Bool, plain: Data) throws -> Data {
        try box.seal(plain, nonce: nonce(index), aad: aad(last))
    }

    func open(index: Int, last: Bool, sealed: Data) throws -> Data {
        try box.open(sealed, nonce: nonce(index), aad: aad(last))
    }

    private func nonce(_ index: Int) -> Data {
        var value = prefix
        value.appendNetwork(UInt32(index))
        return value
    }

    private func aad(_ last: Bool) -> Data { Data("oabi-remote-file".utf8) + Data([last ? 1 : 0]) }
}

enum Ras1 {
    enum Kind: UInt8 { case register = 1, ack, heartbeat, audio }

    struct Packet {
        let kind: Kind
        var sequence: UInt64 = 0
        var timestamp: UInt64 = 0
        var payload: Data = Data()
    }

    private static let magic = Data([0x52, 0x41, 0x53, 0x31, 1])

    static func control(_ kind: Kind, session: Data) -> Data {
        magic + Data([kind.rawValue]) + session
    }

    static func audio(session: Data, sequence: UInt64, timestamp: UInt64, payload: Data) -> Data? {
        guard session.count == 16, (21...1199).contains(payload.count) else { return nil }
        var bytes = control(.audio, session: session)
        bytes.appendNetwork(sequence)
        bytes.appendNetwork(timestamp)
        bytes.append(3)
        bytes.append(payload)
        return bytes
    }

    static func parse(_ bytes: Data, session: Data) -> Packet? {
        guard bytes.count >= 22, session.count == 16, bytes.prefix(5) == magic,
              let kind = Kind(rawValue: bytes[bytes.startIndex + 5]),
              Data(bytes.dropFirst(6).prefix(16)) == session else { return nil }
        if kind != .audio { return bytes.count == 22 ? Packet(kind: kind) : nil }
        let tail = Array(bytes.dropFirst(22))
        guard (21...1199).contains(tail.count - 17), tail[16] == 3 else { return nil }
        let sequence = tail.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        let timestamp = tail[8..<16].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        return Packet(kind: kind, sequence: sequence, timestamp: timestamp, payload: Data(tail.dropFirst(17)))
    }
}

struct SilenceGate {
    private var levels: [Double] = []
    private var recent: [[Int16]] = []
    private var remaining = 0

    mutating func feed(_ pcm: [Int16]) -> [[Int16]] {
        guard !pcm.isEmpty else { return [] }
        let rms = sqrt(pcm.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(pcm.count))
        if levels.count == 100 { levels.removeFirst() }
        levels.append(rms)
        if rms >= max(250, (levels.min() ?? 0) * 2.5) {
            let edge = remaining == 0 ? recent : []
            recent.removeAll(keepingCapacity: true)
            remaining = 20
            return edge + [pcm]
        }
        if remaining > 0 {
            remaining -= 1
            return [pcm]
        }
        if recent.count == 2 { recent.removeFirst() }
        recent.append(pcm)
        return []
    }
}

struct JitterBuffer {
    private var frames: [UInt64: Data] = [:]
    private var last: UInt64?
    private var started = false
    var size: Int { frames.count }

    mutating func add(_ sequence: UInt64, _ packet: Data) {
        guard last.map({ sequence > $0 }) ?? true, frames[sequence] == nil else { return }
        frames[sequence] = packet
        if frames.count > 15, let first = frames.keys.min() {
            frames.removeValue(forKey: first)
            last = first
        }
    }

    mutating func clear() {
        if let latest = frames.keys.max() { last = latest }
        frames.removeAll(keepingCapacity: true)
        started = false
    }

    mutating func pop() -> (sequence: UInt64, packet: Data)? {
        guard let sequence = frames.keys.min() else {
            started = false
            return nil
        }
        guard started || frames.count >= 2,
              let packet = frames.removeValue(forKey: sequence) else { return nil }
        started = true
        last = sequence
        return (sequence, packet)
    }
}
