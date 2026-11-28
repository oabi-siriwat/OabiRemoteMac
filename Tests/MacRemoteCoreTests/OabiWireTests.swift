import Foundation
import XCTest
@testable import MacRemoteCore

final class OabiWireTests: XCTestCase {
    private let key = "ทดสอบ key 123"

    func testRoomUsesExactUTF8() throws {
        let room = try OabiPrivacy.control.channel(key: key)
        XCTAssertEqual(room, "oabi-1a8db9d29429dc827b130daacf77731c10848a62b78b6b28725b41118904b8f3")
        XCTAssertNotEqual(room, try OabiPrivacy.control.channel(key: key + " "))
        XCTAssertNotEqual(try OabiPrivacy.control.channel(key: "\u{E9}"),
                          try OabiPrivacy.control.channel(key: "e\u{301}"))
        XCTAssertEqual(try OabiPrivacy.legacy.channel(key: "1234"), "1234")
        XCTAssertEqual(OabiPrivacy.normal.combine([.legacy]), .control)
    }

    func testVoiceDerivationAndSealMatchPython() throws {
        let stream = OabiCrypto.playbackStream
        let keyBytes = try OabiCrypto.voiceKey(key, stream: stream)
        XCTAssertEqual(keyBytes.hex, "e967249692f32e2680196d3dc57fa8fef2a381dec9aea2b8c0cc89d7e751bccf")
        let prefix = try XCTUnwrap(Data(hex: "01020304", count: 4))
        let cipher = try VoiceCipher(key: key, stream: stream, prefix: prefix)
        let plain = Data("Hello".utf8)
        var packet = try cipher.seal(sequence: 1_234_567, packet: plain)
        XCTAssertEqual(packet.hex, "01020304a4f74216de74c006ce6ed45fb1d8ec6354e02f8fee")
        let receiver = try VoiceCipher(key: key, stream: stream)
        XCTAssertEqual(receiver.open(sequence: 1_234_567, payload: packet), plain)
        XCTAssertNil(cipher.open(sequence: 1_234_568, payload: packet))
        XCTAssertNil(try VoiceCipher(key: key, stream: OabiCrypto.captureStream).open(sequence: 1_234_567, payload: packet))
        packet[packet.count - 1] ^= 1
        XCTAssertNil(cipher.open(sequence: 1_234_567, payload: packet))
    }

    func testFileRecordsAuthenticateTheIndexAndLastFlag() throws {
        let salt = Data((0..<16).map { UInt8($0) })
        let keyBytes = try OabiCrypto.fileKey(key, salt: salt)
        XCTAssertEqual(keyBytes.hex, "152fcecba2950313916f394542d619afa110c3157706c2e1491698bfdecc468b")
        let prefix = try XCTUnwrap(Data(hex: "0102030405060708", count: 8))
        let cipher = try FileCipher(key: key, salt: salt, prefix: prefix)
        let plain = Data("Hello".utf8)
        let middle = try cipher.seal(index: 42, last: false, plain: plain)
        let final = try cipher.seal(index: 42, last: true, plain: plain)
        XCTAssertEqual(middle.hex, "3ead8c096638e6822108d3b75a6480a76100cb55f5")
        XCTAssertEqual(final.hex, "3ead8c09667e8de1dee18240b89be6f2eb8e164d41")
        XCTAssertEqual(try cipher.open(index: 42, last: false, sealed: middle), plain)
        XCTAssertEqual(try cipher.open(index: 42, last: true, sealed: final), plain)
        XCTAssertThrowsError(try cipher.open(index: 42, last: true, sealed: middle))
        XCTAssertThrowsError(try cipher.open(index: 42, last: false, sealed: final))
        XCTAssertThrowsError(try cipher.open(index: 41, last: true, sealed: final))
        XCTAssertThrowsError(try cipher.open(index: 42, last: true, sealed: Data(final.dropLast())))
        let empty = try cipher.seal(index: 0, last: true, plain: Data())
        XCTAssertEqual(empty.hex, "14e502521a7f722dae60d8aaa3660f15")
        XCTAssertEqual(try cipher.open(index: 0, last: true, sealed: empty), Data())
    }

    func testEncryptedFileSizesMatchChunkBoundaries() {
        let record = OabiCrypto.recordBytes
        XCTAssertEqual(OabiCrypto.storedSize(0), 16)
        XCTAssertEqual(OabiCrypto.plainSize(0, index: 0), 0)
        XCTAssertEqual(OabiCrypto.storedSize(record), 1_048_576)
        XCTAssertEqual(OabiCrypto.storedSize(4 * record), OabiCrypto.chunkBytes)
        XCTAssertEqual(OabiCrypto.recordCount(record + 1), 2)
        XCTAssertEqual(OabiCrypto.plainSize(record + 1, index: 1), 1)
        XCTAssertEqual(OabiCrypto.recordCount(OabiCrypto.maxFileSize), 701)
        XCTAssertEqual(OabiCrypto.storedSize(OabiCrypto.maxFileSize), OabiCrypto.maxFileSize + 701 * 16)
    }

    func testRAS1NetworkLayout() throws {
        let session = try XCTUnwrap(Data(hex: "00112233445566778899aabbccddeeff", count: 16))
        for kind in [Ras1.Kind.register, .ack, .heartbeat] {
            let control = Ras1.control(kind, session: session)
            XCTAssertEqual(control.hex, "52415331010\(kind.rawValue)" + session.hex)
            XCTAssertEqual(Ras1.parse(control, session: session)?.kind, kind)
            XCTAssertNil(Ras1.parse(control + Data([0]), session: session))
        }
        let hex = "01020304a4f74216de74c006ce6ed45fb1d8ec6354e02f8fee"
        let payload = try XCTUnwrap(Data(hex: hex, count: 25))
        let bytes = try XCTUnwrap(Ras1.audio(session: session, sequence: 1_234_567, timestamp: 0x101112131415, payload: payload))
        XCTAssertEqual(bytes.hex, "524153310104" + session.hex + "000000000012d687000010111213141503" + hex)
        let packet = try XCTUnwrap(Ras1.parse(bytes, session: session))
        XCTAssertEqual(packet.kind, .audio)
        XCTAssertEqual(packet.sequence, 1_234_567)
        XCTAssertEqual(packet.timestamp, 0x101112131415)
        XCTAssertEqual(packet.payload, payload)
        XCTAssertNil(Ras1.parse(bytes, session: Data(count: 16)))
        for index in [0, 4, 38] {
            var changed = bytes
            changed[index] ^= 1
            XCTAssertNil(Ras1.parse(changed, session: session))
        }
        XCTAssertNil(Ras1.parse(Data(bytes.prefix(39)), session: session))
        XCTAssertNil(Ras1.audio(session: session, sequence: 0, timestamp: 0, payload: Data(count: 1200)))
    }

    func testPrivacyIntersection() {
        let options: [OabiPrivacy] = [.control, .normal, .mic, .files]
        let expected: [[OabiPrivacy]] = [
            [.control, .control, .control, .control],
            options,
            [.control, .mic, .mic, .control],
            [.control, .files, .control, .files],
        ]
        for (row, own) in options.enumerated() {
            XCTAssertEqual(own.combine([]), .control)
            XCTAssertEqual(OabiPrivacy(rawValue: own.rawValue), own)
            for (column, peer) in options.enumerated() {
                XCTAssertEqual(own.combine([peer]), expected[row][column])
            }
        }
        XCTAssertEqual(OabiPrivacy.normal.combine([.mic, .files]), .control)
        XCTAssertNil(OabiPrivacy(rawValue: "bad"))
    }

    func testSilenceGateKeepsTheEdgesOfSpeech() {
        var gate = SilenceGate()
        let quiet = [Int16](repeating: 40, count: 960)
        let loud = [Int16](repeating: 1000, count: 960)
        for _ in 0..<100 { XCTAssertTrue(gate.feed(quiet).isEmpty) }
        XCTAssertEqual(gate.feed(loud), [quiet, quiet, loud])
        for _ in 0..<20 { XCTAssertEqual(gate.feed(quiet), [quiet]) }
        XCTAssertTrue(gate.feed(quiet).isEmpty)
    }

    func testJitterReordersAndWaitsForTwoAfterAnUnderrun() throws {
        var jitter = JitterBuffer()
        jitter.add(101, Data([2]))
        XCTAssertNil(jitter.pop())
        jitter.add(100, Data([1]))
        jitter.add(100, Data([4]))
        let first = try XCTUnwrap(jitter.pop())
        XCTAssertEqual(first.sequence, 100)
        XCTAssertEqual(first.packet, Data([1]))
        XCTAssertEqual(jitter.pop()?.sequence, 101)
        XCTAssertNil(jitter.pop())
        jitter.add(99, Data([0]))
        XCTAssertEqual(jitter.size, 0)
        jitter.add(102, Data([3]))
        XCTAssertNil(jitter.pop())
        for sequence in 103...122 { jitter.add(UInt64(sequence), Data([0])) }
        XCTAssertEqual(jitter.size, 15)
        jitter.clear()
        jitter.add(122, Data([0]))
        XCTAssertEqual(jitter.size, 0)
    }
}
