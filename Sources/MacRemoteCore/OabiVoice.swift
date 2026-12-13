@preconcurrency import AVFoundation
import COpus
import Foundation
import Network

// All network, Opus and engine state belongs to the direction's serial queue.
// The input tap owns its converter and passes copied PCM back to that queue.
final class OabiVoiceDirection: @unchecked Sendable {
    private let queue = DispatchQueue(label: "net.oabi.remote.voice", qos: .userInitiated)
    private let stopLock = NSLock()
    private var stopping = false
    private let key: String
    private let room: String
    private let capture: Bool
    private let failed: @Sendable () -> Void

    private var running = false
    private var muted = false
    private var generation = 0
    private var tcp: NWConnection?
    private var udp: NWConnection?
    private var timer: DispatchSourceTimer?
    private var hello = Data()
    private var session = Data()
    private var cipher: VoiceCipher?
    private var codec: OpaquePointer?
    private var nextTCP = 0.0
    private var tcpInterval = 0.0
    private var lifetime = 0.0
    private var nextRegister = 0.0
    private var registerDelay = 0.25
    private var validUntil = 0.0
    private var nextUDP = 0.0
    private var startedAt = 0.0
    private var retryDelay = 0.5
    private var sequence = UInt64(Date().timeIntervalSince1970 * 1_000_000)

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var playFormat: AVAudioFormat?
    private var tapInstalled = false
    private var pcm: [Int16] = []
    private var gate = SilenceGate()
    private var jitter = JitterBuffer()
    private var playoutLast: UInt64?
    private var recovered: [[Int16]] = []
    private var scheduled = 0
    private var playbackGeneration = 0
    private var playbackRetry = PlaybackRetry()

    init(key: String, room: String, capture: Bool, muted: Bool = false, failed: @escaping @Sendable () -> Void) {
        self.key = key
        self.room = room
        self.capture = capture
        self.muted = muted
        self.failed = failed
    }

    func start() {
        queue.async {
            guard !self.isStopping else { return }
            self.running = true
            do {
                self.cipher = try VoiceCipher(key: self.key, stream: self.stream)
                var status: Int32 = 0
                self.codec = self.capture ? oabi_opus_encoder_create() : opus_decoder_create(48_000, 1, &status)
                guard self.codec != nil else { throw WireError.unavailable }
                self.connect()
            } catch {
                self.audioFailed()
            }
        }
    }

    func stop() {
        stopLock.withLock { stopping = true }
        queue.async { self.shutdown() }
    }

    private var isStopping: Bool { stopLock.withLock { stopping } }

    func setMuted(_ muted: Bool) {
        queue.async {
            self.muted = muted
            if muted { self.clearPlayback() }
        }
    }

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var stream: String { capture ? OabiCrypto.captureStream : OabiCrypto.playbackStream }

    private func connect() {
        guard running else { return }
        startedAt = now
        let attempt = generation
        let options = NWProtocolTCP.Options()
        options.noDelay = true
        options.detectDeadLink()
        let socket = NWConnection(host: "oabi.net", port: 6838, using: NWParameters(tls: nil, tcp: options))
        tcp = socket
        socket.stateUpdateHandler = { [weak self] state in
            guard let self, self.isCurrent(attempt) else { return }
            switch state {
            case .ready:
                let firstLine: [String: String] = ["role": self.capture ? "publisher" : "subscriber",
                                                   "stream": self.stream, "key": self.room]
                guard let data = try? JSONEncoder().encode(firstLine) else {
                    self.retry(attempt)
                    return
                }
                self.send(data + Data([10]), on: self.tcp, attempt: attempt)
                self.readTCP(attempt)
            case .waiting, .failed, .cancelled:
                self.retry(attempt)
            default:
                break
            }
        }
        socket.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.session.isEmpty else { return }
            self.retry(attempt)
        }
    }

    private func isCurrent(_ attempt: Int) -> Bool { running && !isStopping && generation == attempt }

    private struct Handshake: Decodable {
        let status: String
        let session_id: String
        let udp_port: UInt16
        let tcp_heartbeat_interval_ms: Int32
        let udp_session_timeout_ms: Int32
        let udp_audio_payload_max_bytes: Int
    }

    private func readTCP(_ attempt: Int) {
        tcp?.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, error in
            guard let self, self.isCurrent(attempt) else { return }
            guard !done, error == nil else { self.retry(attempt); return }
            if self.session.isEmpty, let data {
                self.hello.append(data)
                if let newline = self.hello.firstIndex(of: 10), newline <= 4096 {
                    self.acceptHandshake(Data(self.hello.prefix(upTo: newline)), attempt: attempt)
                    self.hello.removeAll()
                } else if self.hello.count > 4096 {
                    self.retry(attempt)
                }
            }
            if self.isCurrent(attempt) { self.readTCP(attempt) }
        }
    }

    private func acceptHandshake(_ reply: Data, attempt: Int) {
        guard let response = try? JSONDecoder().decode(Handshake.self, from: reply),
              response.status == "ok", response.session_id == response.session_id.lowercased(),
              let identifier = Data(hex: response.session_id, count: 16),
              let port = NWEndpoint.Port(rawValue: response.udp_port), response.udp_port > 0,
              response.tcp_heartbeat_interval_ms > 0, response.udp_session_timeout_ms > 0,
              response.udp_audio_payload_max_bytes >= 1200 else {
            retry(attempt)
            return
        }
        session = identifier
        tcpInterval = Double(response.tcp_heartbeat_interval_ms) / 1000
        lifetime = Double(response.udp_session_timeout_ms) / 1000
        nextTCP = now + tcpInterval
        var udpHost = NWEndpoint.Host("oabi.net")
        if let endpoint = tcp?.currentPath?.remoteEndpoint, case let .hostPort(address, _) = endpoint {
            // Register with the same server address that issued the session ID.
            udpHost = address
        }
        let socket = NWConnection(host: udpHost, port: port, using: .udp)
        udp = socket
        socket.stateUpdateHandler = { [weak self] state in
            guard let self, self.isCurrent(attempt) else { return }
            switch state {
            case .ready: self.readUDP(attempt)
            case .waiting, .failed, .cancelled: self.retry(attempt)
            default: break
            }
        }
        socket.start(queue: queue)
        let ticker = DispatchSource.makeTimerSource(queue: queue)
        ticker.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
        ticker.setEventHandler { [weak self] in self?.tick(attempt) }
        timer = ticker
        ticker.resume()
    }

    private func readUDP(_ attempt: Int) {
        udp?.receiveMessage { [weak self] data, _, _, error in
            guard let self, self.isCurrent(attempt) else { return }
            guard error == nil else { self.retry(attempt); return }
            if let data, let packet = Ras1.parse(data, session: self.session) {
                switch packet.kind {
                case .ack:
                    let time = self.now
                    self.validUntil = time + self.lifetime
                    self.nextRegister = time + self.lifetime * 2 / 3
                    self.registerDelay = 0.25
                case .audio where !self.capture && !self.muted && self.now < self.validUntil:
                    if let plain = self.cipher?.open(sequence: packet.sequence, payload: packet.payload) {
                        self.jitter.add(packet.sequence, plain)
                    }
                default: break
                }
            }
            self.readUDP(attempt)
        }
    }

    private func send(_ data: Data, on connection: NWConnection?, attempt: Int) {
        connection?.send(content: data, completion: .contentProcessed { [weak self] error in
            if error != nil { self?.retry(attempt) }
        })
    }

    private func tick(_ attempt: Int) {
        guard isCurrent(attempt) else { return }
        let time = now
        if time >= nextTCP {
            send(Data("{\"type\":\"heartbeat\"}\n".utf8), on: tcp, attempt: attempt)
            nextTCP = time + tcpInterval
        }
        if time >= nextRegister {
            send(Ras1.control(.register, session: session), on: udp, attempt: attempt)
            nextRegister = time + registerDelay
            registerDelay = min(4, registerDelay * 2)
        }
        if time >= validUntil {
            if capture && engine != nil { stopEngine() }
            if !capture && (scheduled > 0 || playoutLast != nil || jitter.size > 0) { clearPlayback() }
            return
        }
        if time >= nextUDP {
            send(Ras1.control(.heartbeat, session: session), on: udp, attempt: attempt)
            nextUDP = time + 5
        }
        do {
            if capture {
                if engine?.isRunning != true {
                    stopEngine()
                    try openMicrophone(attempt)
                }
            } else if !muted {
                if engine?.isRunning != true {
                    guard time >= playbackRetry.next else { return }
                    clearPlayback()
                    stopEngine()
                    try openPlayback()
                    playbackRetry = PlaybackRetry()
                }
                schedulePlayback()
            }
        } catch {
            if capture {
                audioFailed()
            } else if playbackRetry.failed(at: time) {
                failed()
            }
        }
    }

    private func openMicrophone(_ attempt: Int) throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let converter = MicrophoneConverter(input: format) else { throw WireError.unavailable }
        input.installTap(onBus: 0, bufferSize: 960, format: format) { [weak self] buffer, _ in
            guard let self, let samples = converter.convert(buffer) else { return }
            self.queue.async { [weak self] in self?.sendMicrophone(samples, attempt: attempt) }
        }
        self.engine = engine
        tapInstalled = true
        try engine.start()
    }

    private func sendMicrophone(_ samples: [Int16], attempt: Int) {
        guard isCurrent(attempt), now < validUntil, let cipher, let codec else { return }
        pcm.append(contentsOf: samples)
        while pcm.count >= 960 {
            let frame = Array(pcm.prefix(960))
            pcm.removeFirst(960)
            for samples in gate.feed(frame) {
                guard !isStopping else { return }
                var bytes = [UInt8](repeating: 0, count: 1179)
                let count = samples.withUnsafeBufferPointer { source in
                    bytes.withUnsafeMutableBufferPointer { destination in
                        opus_encode(codec, source.baseAddress!, 960, destination.baseAddress!, 1179)
                    }
                }
                guard count > 0 else { continue }
                sequence &+= 1
                let timestamp = UInt64(Date().timeIntervalSince1970 * 1000)
                guard let sealed = try? cipher.seal(sequence: sequence, packet: Data(bytes.prefix(Int(count)))),
                      let packet = Ras1.audio(session: session, sequence: sequence, timestamp: timestamp,
                                              payload: sealed) else { continue }
                send(packet, on: udp, attempt: attempt)
            }
        }
    }

    private func openPlayback() throws {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1) else {
            throw WireError.unavailable
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        self.engine = engine
        self.player = player
        playFormat = format
    }

    private func decode(_ packet: Data?, fec: Bool) -> [Int16]? {
        guard let codec else { return nil }
        let bytes = packet ?? Data()
        var pcm = [Int16](repeating: 0, count: 960)
        let count = bytes.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
            pcm.withUnsafeMutableBufferPointer { output in
                opus_decode(codec, bytes.isEmpty ? nil : input.bindMemory(to: UInt8.self).baseAddress,
                            Int32(bytes.count), output.baseAddress!, 960, fec ? 1 : 0)
            }
        }
        return count > 0 ? Array(pcm.prefix(Int(count))) : nil
    }

    private func nextPlayback() -> [Int16]? {
        if !recovered.isEmpty { return recovered.removeFirst() }
        while jitter.size > 6, let old = jitter.pop() {
            _ = decode(old.packet, fec: false)
            playoutLast = old.sequence
        }
        guard let frame = jitter.pop() else { return nil }
        let missing = playoutLast.map { frame.sequence &- $0 &- 1 } ?? 0
        if (1...3).contains(missing) {
            for _ in 0..<missing {
                if let pcm = decode(frame.packet, fec: true) ?? decode(nil, fec: false) { recovered.append(pcm) }
            }
        }
        playoutLast = frame.sequence
        if let pcm = decode(frame.packet, fec: false) { recovered.append(pcm) }
        return recovered.isEmpty ? nil : recovered.removeFirst()
    }

    private func schedulePlayback() {
        guard let player, let playFormat else { return }
        let version = playbackGeneration
        while scheduled < 3, let next = nextPlayback(),
              let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(next.count)),
              let channel = buffer.floatChannelData?[0] {
            // AVAudioPlayerNode uses the mixer's floating-point format.
            buffer.frameLength = AVAudioFrameCount(next.count)
            for index in next.indices { channel[index] = Float(next[index]) / 32_768 }
            scheduled += 1
            player.scheduleBuffer(buffer, completionCallbackType: .dataRendered) { [weak self] _ in
                guard let self else { return }
                self.queue.async {
                    if version == self.playbackGeneration { self.scheduled -= 1 }
                }
            }
        }
        if scheduled > 0, !player.isPlaying { player.play() }
    }

    private func clearPlayback() {
        playbackGeneration += 1
        player?.stop()
        jitter.clear()
        recovered.removeAll()
        playoutLast = nil
        scheduled = 0
    }

    private func stopEngine() {
        engine?.stop()
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0) }
        tapInstalled = false
        engine = nil
        player = nil
        playFormat = nil
        pcm.removeAll(keepingCapacity: true)
        gate = SilenceGate()
    }

    private func closeLink() {
        generation += 1
        timer?.cancel()
        timer = nil
        tcp?.cancel()
        tcp = nil
        udp?.cancel()
        udp = nil
        hello.removeAll()
        session.removeAll()
        nextRegister = 0
        registerDelay = 0.25
        validUntil = 0
        nextUDP = 0
        clearPlayback()
        jitter = JitterBuffer()
        stopEngine()
    }

    private func retry(_ attempt: Int) {
        guard isCurrent(attempt) else { return }
        closeLink()
        if now - startedAt > 10 { retryDelay = 0.5 }
        let retry = generation
        queue.asyncAfter(deadline: .now() + retryDelay) { [weak self] in
            if let self, self.isCurrent(retry) { self.connect() }
        }
        retryDelay = min(15, retryDelay * 2)
    }

    private func shutdown() {
        running = false
        closeLink()
        if let codec {
            if capture { opus_encoder_destroy(codec) } else { opus_decoder_destroy(codec) }
        }
        codec = nil
        cipher = nil
    }

    private func audioFailed() {
        shutdown()
        if !isStopping { failed() }
    }
}

/// Opening the speakers can fail for a moment while the output device changes (headphones plugged in or out),
/// so it is tried again every second; the user is told once, after three failures in a row.
struct PlaybackRetry {
    private(set) var next = 0.0
    private var failures = 0

    /// Returns true when the user should be told.
    mutating func failed(at time: Double) -> Bool {
        next = time + 1
        failures += 1
        return failures == 3
    }
}

private final class MicrophoneConverter: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat

    init?(input: AVAudioFormat) {
        guard let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000,
                                         channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { return nil }
        self.outputFormat = output
        self.converter = converter
        if input.channelCount > 1 { converter.downmix = true }
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Int16]? {
        let capacity = ceil(Double(buffer.frameLength) * 48_000 / buffer.format.sampleRate) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: AVAudioFrameCount(capacity)) else {
            return nil
        }
        let input = ConverterInput(buffer)
        let status = converter.convert(to: output, error: nil) { _, status in
            if let data = input.take() {
                status.pointee = .haveData
                return data
            }
            status.pointee = .noDataNow
            return nil
        }
        guard status != .error, let samples = output.int16ChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: samples, count: Int(output.frameLength)))
    }
}

// AVAudioConverter calls the input block synchronously during one tap invocation.
private final class ConverterInput: @unchecked Sendable {
    private var buffer: AVAudioPCMBuffer?
    init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    func take() -> AVAudioPCMBuffer? {
        defer { buffer = nil }
        return buffer
    }
}
