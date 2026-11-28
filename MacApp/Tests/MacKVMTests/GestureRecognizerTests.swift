import XCTest
@testable import MacKVM

final class GestureRecognizerTests: XCTestCase {
    func testThreeFingerDirectionalSwipes() {
        let rec = GestureRecognizer(swipeThreshold: 0.14)

        XCTAssertNil(rec.process(fingerCount: 3, centroidX: 0.50, centroidY: 0.50, timestamp: 1.00).triggered)
        let res = rec.process(fingerCount: 3, centroidX: 0.30, centroidY: 0.52, timestamp: 1.05)
        XCTAssertEqual(res.triggered, .threeFingerLeft)
        XCTAssertTrue(res.shouldSuppressPointer)

        // Subsequent motion in same touch does not re-trigger
        XCTAssertNil(rec.process(fingerCount: 3, centroidX: 0.10, centroidY: 0.52, timestamp: 1.10).triggered)

        // Lifting resets for next swipe
        XCTAssertFalse(rec.process(fingerCount: 0, centroidX: 0, centroidY: 0, timestamp: 1.20).shouldSuppressPointer)
        XCTAssertNil(rec.process(fingerCount: 3, centroidX: 0.50, centroidY: 0.50, timestamp: 2.00).triggered)
        XCTAssertEqual(rec.process(fingerCount: 3, centroidX: 0.51, centroidY: 0.70, timestamp: 2.05).triggered, .threeFingerUp)
    }

    func testFourFingerLandingUpgradeDoesNotMisfireAsThreeFinger() {
        let rec = GestureRecognizer(swipeThreshold: 0.14)

        // 3 fingers land first, then 4th finger joins 12ms later
        XCTAssertNil(rec.process(fingerCount: 3, centroidX: 0.50, centroidY: 0.50, timestamp: 1.00).triggered)
        XCTAssertNil(rec.process(fingerCount: 4, centroidX: 0.48, centroidY: 0.50, timestamp: 1.012).triggered)

        // Swiping right triggers 4-finger right (not 3-finger)
        let out = rec.process(fingerCount: 4, centroidX: 0.68, centroidY: 0.51, timestamp: 1.06)
        XCTAssertEqual(out.triggered, .fourFingerRight)
    }
}
