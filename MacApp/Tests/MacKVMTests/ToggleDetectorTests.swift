import CoreGraphics
import XCTest
@testable import MacKVM

final class ToggleDetectorTests: XCTestCase {
    func testDoubleRightOptionTriggersWithinWindow() {
        let detector = ToggleDetector(shortcut: .doubleRightOption, doubleTapWindow: 0.30)

        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: .maskAlternate), timestamp: 1.00))
        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: []), timestamp: 1.08))
        XCTAssertTrue(detector.process(.flagsChanged(keyCode: 0x3D, flags: .maskAlternate), timestamp: 1.25))
    }

    func testDoubleRightOptionExpiresAndCancelsOnInterveningKey() {
        let detector = ToggleDetector(shortcut: .doubleRightOption, doubleTapWindow: 0.30)

        // Expired window
        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: .maskAlternate), timestamp: 1.00))
        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: []), timestamp: 1.10))
        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: .maskAlternate), timestamp: 1.45))

        // Intervening key cancels pending sequence
        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: []), timestamp: 1.50))
        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: .maskAlternate), timestamp: 2.00))
        XCTAssertFalse(detector.process(.keyDown(keyCode: 0x00, flags: []), timestamp: 2.05))
        XCTAssertFalse(detector.process(.flagsChanged(keyCode: 0x3D, flags: .maskAlternate), timestamp: 2.15))
    }

    func testDoubleFnAndCombos() {
        let fnDetector = ToggleDetector(shortcut: .doubleFn, doubleTapWindow: 0.30)
        XCTAssertFalse(fnDetector.process(.flagsChanged(keyCode: 0x3F, flags: .maskSecondaryFn), timestamp: 10.0))
        XCTAssertFalse(fnDetector.process(.flagsChanged(keyCode: 0x3F, flags: []), timestamp: 10.05))
        XCTAssertTrue(fnDetector.process(.flagsChanged(keyCode: 0x3F, flags: .maskSecondaryFn), timestamp: 10.20))

        let optEsc = ToggleDetector(shortcut: .optionEsc)
        XCTAssertFalse(optEsc.process(.keyDown(keyCode: 0x35, flags: []), timestamp: 1.0))
        XCTAssertTrue(optEsc.process(.keyDown(keyCode: 0x35, flags: .maskAlternate), timestamp: 1.1))

        let ctrlTick = ToggleDetector(shortcut: .ctrlBacktick)
        XCTAssertTrue(ctrlTick.process(.keyDown(keyCode: 0x32, flags: .maskControl), timestamp: 1.2))
    }
}
