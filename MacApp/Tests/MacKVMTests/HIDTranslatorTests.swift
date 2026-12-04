import CoreGraphics
import XCTest
@testable import MacKVM

private final class PacketRecorder: @unchecked Sendable {
    var packets: [Data] = []
    func record(_ data: Data) {
        packets.append(data)
    }
}

final class HIDTranslatorTests: XCTestCase {
    func testKeyTranslationAndModifierSwap() {
        let translator = HIDTranslator(startTimer: false)
        let recorder = PacketRecorder()
        translator.packetSender = { recorder.record($0) }

        translator.updateConfig(
            sensitivity: 1.0,
            scrollSensitivity: 1.0,
            invertScroll: false,
            modifierMapping: ModifierMappingConfig(commandTarget: .ctrl, controlTarget: .win, optionTarget: .alt)
        )

        // Mac Cmd+C (0x08) -> Windows Ctrl+C (usage 0x06, modifier 0x01)
        translator.handleKeyEvent(keyCode: 0x08, isDown: true, flags: .maskCommand)
        XCTAssertEqual(recorder.packets.count, 1)
        XCTAssertEqual([UInt8](recorder.packets[0]), [0x02, 0x01, 0x06, 0x01, 0x00])
    }

    func testDeltaCoalescingAndClampingPreservesRemainder() {
        let translator = HIDTranslator(startTimer: false)
        let recorder = PacketRecorder()
        translator.packetSender = { recorder.record($0) }

        translator.updateConfig(
            sensitivity: 1.0,
            scrollSensitivity: 1.0,
            invertScroll: true,
            modifierMapping: ModifierMappingConfig()
        )

        translator.handleMouseMove(dx: 100.6, dy: -5.0)
        translator.handleMouseMove(dx: 50.0, dy: -5.0) // total dx = 150.6
        translator.handleScroll(deltaY: 4.0) // inverted -> -4

        translator.flushCoalescedMouseDelta()
        XCTAssertEqual(recorder.packets.count, 1)
        let first = [UInt8](recorder.packets[0])
        XCTAssertEqual(Int8(bitPattern: first[2]), 127)
        XCTAssertEqual(Int8(bitPattern: first[3]), -10)
        XCTAssertEqual(Int8(bitPattern: first[4]), -4)

        // Remaining 23.6 -> 23 on next flush
        translator.flushCoalescedMouseDelta()
        XCTAssertEqual(recorder.packets.count, 2)
        let second = [UInt8](recorder.packets[1])
        XCTAssertEqual(Int8(bitPattern: second[2]), 23)
    }

    func testImmediateFirstScrollDispatchAndTightCoalescing() {
        XCTAssertTrue((2000...3000).contains(HIDTranslator.coalesceIntervalUs))

        let translator = HIDTranslator(startTimer: true)
        let recorder = PacketRecorder()
        translator.packetSender = { recorder.record($0) }
        translator.updateConfig(
            sensitivity: 1.0,
            scrollSensitivity: 1.0,
            invertScroll: false,
            modifierMapping: ModifierMappingConfig()
        )

        // First scroll tick must dispatch immediately without waiting for the pacer timer.
        translator.handleScroll(deltaY: 3.0)
        XCTAssertEqual(recorder.packets.count, 1)
        XCTAssertEqual(Int8(bitPattern: [UInt8](recorder.packets[0])[4]), 3)

        // Subsequent event while pacer is active coalesces and flushes within ~2.5 ms.
        translator.handleMouseMove(dx: 7.0, dy: -4.0)
        XCTAssertEqual(recorder.packets.count, 1)

        let exp = expectation(description: "Coalesced delta flushes within tight interval")
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(12)) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(recorder.packets.count, 2)
        let second = [UInt8](recorder.packets[1])
        XCTAssertEqual(Int8(bitPattern: second[2]), 7)
        XCTAssertEqual(Int8(bitPattern: second[3]), -4)
    }
}
