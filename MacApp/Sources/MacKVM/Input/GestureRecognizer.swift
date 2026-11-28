import Foundation

public struct GestureFrameOutput: Equatable, Sendable {
    public let triggered: GestureTrigger?
    public let shouldSuppressPointer: Bool

    public init(triggered: GestureTrigger?, shouldSuppressPointer: Bool) {
        self.triggered = triggered
        self.shouldSuppressPointer = shouldSuppressPointer
    }
}

public final class GestureRecognizer {
    public var swipeThreshold: Double
    private let settleDelay: TimeInterval = 0.02

    private var trackedFingerCount = 0
    private var touchStartTime: TimeInterval = 0
    private var startX: Double = 0
    private var startY: Double = 0
    private var triggeredInCurrentTouch = false

    public init(swipeThreshold: Double = 0.14) {
        self.swipeThreshold = swipeThreshold
    }

    public func reset() {
        trackedFingerCount = 0
        touchStartTime = 0
        startX = 0
        startY = 0
        triggeredInCurrentTouch = false
    }

    public func process(
        fingerCount: Int,
        centroidX: Double,
        centroidY: Double,
        timestamp: TimeInterval
    ) -> GestureFrameOutput {
        if fingerCount <= 1 {
            reset()
            return GestureFrameOutput(triggered: nil, shouldSuppressPointer: false)
        }

        let suppress = fingerCount >= 3 || triggeredInCurrentTouch
        if triggeredInCurrentTouch {
            return GestureFrameOutput(triggered: nil, shouldSuppressPointer: suppress)
        }

        guard fingerCount == 3 || fingerCount == 4 else {
            trackedFingerCount = 0
            return GestureFrameOutput(triggered: nil, shouldSuppressPointer: suppress)
        }

        // Start or upgrade (e.g. 3 -> 4 finger landing) before trigger fires.
        if trackedFingerCount == 0 || fingerCount > trackedFingerCount {
            trackedFingerCount = fingerCount
            touchStartTime = timestamp
            startX = centroidX
            startY = centroidY
            return GestureFrameOutput(triggered: nil, shouldSuppressPointer: true)
        }

        if fingerCount < trackedFingerCount {
            trackedFingerCount = fingerCount
            touchStartTime = timestamp
            startX = centroidX
            startY = centroidY
            return GestureFrameOutput(triggered: nil, shouldSuppressPointer: true)
        }

        guard (timestamp - touchStartTime) >= settleDelay else {
            return GestureFrameOutput(triggered: nil, shouldSuppressPointer: true)
        }

        let dx = centroidX - startX
        let dy = centroidY - startY
        let absX = abs(dx)
        let absY = abs(dy)
        guard max(absX, absY) >= swipeThreshold else {
            return GestureFrameOutput(triggered: nil, shouldSuppressPointer: true)
        }

        triggeredInCurrentTouch = true
        let trigger = resolveTrigger(fingerCount: trackedFingerCount, dx: dx, dy: dy)
        return GestureFrameOutput(triggered: trigger, shouldSuppressPointer: true)
    }

    private func resolveTrigger(fingerCount: Int, dx: Double, dy: Double) -> GestureTrigger? {
        let horizontal = abs(dx) >= abs(dy)
        switch (fingerCount, horizontal) {
        case (3, true): return dx >= 0 ? .threeFingerRight : .threeFingerLeft
        case (3, false): return dy >= 0 ? .threeFingerUp : .threeFingerDown
        case (4, true): return dx >= 0 ? .fourFingerRight : .fourFingerLeft
        case (4, false): return dy >= 0 ? .fourFingerUp : .fourFingerDown
        default: return nil
        }
    }
}
