import XCTest
@testable import MacKVM

final class ProtocolTests: XCTestCase {
    func testMousePacketEncodingAndClamping() {
        let packet = KVMPacket.mouse(
            buttons: [.left, .forward],
            dx: KVMPacket.clampInt8(200),
            dy: KVMPacket.clampInt8(-250),
            scroll: -3
        )
        XCTAssertEqual(packet.count, 5)
        let bytes = [UInt8](packet)
        XCTAssertEqual(bytes[0], 0x01)
        XCTAssertEqual(bytes[1], 0x11)
        XCTAssertEqual(Int8(bitPattern: bytes[2]), 127)
        XCTAssertEqual(Int8(bitPattern: bytes[3]), -127)
        XCTAssertEqual(Int8(bitPattern: bytes[4]), -3)
    }

    func testKeyboardAndControlPackets() {
        let keyDown = KVMPacket.keyboard(isDown: true, usageID: 0x04, modifiers: [.leftCtrl, .leftShift])
        XCTAssertEqual([UInt8](keyDown), [0x02, 0x01, 0x04, 0x03, 0x00])

        let release = KVMPacket.releaseAll()
        XCTAssertEqual([UInt8](release), [0x03, 0x00, 0x00, 0x00, 0x00])

        let ping = KVMPacket.heartbeatPing(sequenceID: 42)
        XCTAssertEqual([UInt8](ping), [0x04, 42, 0x00, 0x00, 0x00])

        let keepAwake = KVMPacket.keepAwakeConfig(enabled: true, maxIdleSeconds: 110)
        XCTAssertEqual([UInt8](keepAwake), [0x06, 0x01, 110, 0x00, 0x00])

        let serialMode = KVMPacket.setTransportMode(serialEnabled: true)
        XCTAssertEqual([UInt8](serialMode), [0x07, 0x01, 0x00, 0x00, 0x00])
    }

    func testDecodeStatusPong() {
        let valid = Data([0x05, 0x09, 0x01, 0x01, 0x06])
        let pong = KVMPacket.decodeStatusPong(valid)
        XCTAssertEqual(
            pong,
            StatusPong(sequenceID: 9, bleConnected: true, keepAwakeArmed: true, bleIntervalUnits: 6)
        )
        XCTAssertEqual(pong?.bleIntervalMs, 7.5)
        XCTAssertEqual(pong?.bleRateHz, 133)

        XCTAssertNil(KVMPacket.decodeStatusPong(Data([0x04, 0x09, 0x01, 0x01, 0x00])))
        XCTAssertNil(KVMPacket.decodeStatusPong(Data([0x05, 0x09, 0x01])))
    }
}
