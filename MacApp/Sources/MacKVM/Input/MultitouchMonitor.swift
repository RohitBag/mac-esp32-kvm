import Foundation
import os

private struct MTPoint {
    var x: Float
    var y: Float
}

private struct MTVector {
    var position: MTPoint
    var velocity: MTPoint
}

private struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: UInt32
    var fingerID: Int32
    var handID: Int32
    var normalized: MTVector
    var size: Float
    var zero1: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: MTVector
    var zero2: Int32
    var zero3: Int32
    var density: Float
}

public final class MultitouchMonitor: @unchecked Sendable {
    public var onGestureTriggered: ((GestureTrigger) -> Void)?
    public var onPointerSuppression: ((_ suppressUntilUptime: TimeInterval) -> Void)?

    private typealias MTDeviceRef = UnsafeMutableRawPointer
    private typealias ContactCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterFn = @convention(c) (MTDeviceRef, ContactCallback) -> Void
    private typealias UnregisterFn = @convention(c) (MTDeviceRef, ContactCallback) -> Void
    private typealias StartStopFn = @convention(c) (MTDeviceRef, Int32) -> Void

    private static let lock = NSLock()
    private nonisolated(unsafe) static weak var activeInstance: MultitouchMonitor?

    private let logger = Logger(subsystem: "com.mackvm.controller", category: "Multitouch")
    private let recognizer = GestureRecognizer()
    private let stateLock = NSLock()

    private var frameworkHandle: UnsafeMutableRawPointer?
    private var devices: [MTDeviceRef] = []
    private var isRunning = false
    private var isEnabled = true

    public init() {}

    deinit {
        stop()
    }

    public func updateConfig(enabled: Bool, swipeThreshold: Double) {
        stateLock.lock()
        isEnabled = enabled
        recognizer.swipeThreshold = swipeThreshold
        if !enabled { recognizer.reset() }
        stateLock.unlock()
    }

    public func start() {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !isRunning, isEnabled else { return }
        guard let handle = loadFramework() else {
            logger.error("MultitouchSupport.framework unavailable.")
            return
        }
        guard let createSym = dlsym(handle, "MTDeviceCreateList"),
              let regSym = dlsym(handle, "MTRegisterContactFrameCallback"),
              let startSym = dlsym(handle, "MTDeviceStart") else {
            return
        }

        let createList = unsafeBitCast(createSym, to: CreateListFn.self)
        let register = unsafeBitCast(regSym, to: RegisterFn.self)
        let startDev = unsafeBitCast(startSym, to: StartStopFn.self)

        guard let cfList = createList()?.takeRetainedValue() else { return }
        let count = CFArrayGetCount(cfList)
        guard count > 0 else { return }

        MultitouchMonitor.lock.lock()
        MultitouchMonitor.activeInstance = self
        MultitouchMonitor.lock.unlock()

        devices.removeAll()
        for i in 0..<count {
            if let raw = CFArrayGetValueAtIndex(cfList, i) {
                let dev = UnsafeMutableRawPointer(mutating: raw)
                register(dev, MultitouchMonitor.contactCallback)
                startDev(dev, 0)
                devices.append(dev)
            }
        }
        recognizer.reset()
        isRunning = true
    }

    public func stop() {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard isRunning else { return }
        if let handle = frameworkHandle,
           let unregSym = dlsym(handle, "MTUnregisterContactFrameCallback"),
           let stopSym = dlsym(handle, "MTDeviceStop") {
            let unregister = unsafeBitCast(unregSym, to: UnregisterFn.self)
            let stopDev = unsafeBitCast(stopSym, to: StartStopFn.self)
            for dev in devices {
                unregister(dev, MultitouchMonitor.contactCallback)
                stopDev(dev, 0)
            }
        }
        devices.removeAll()
        recognizer.reset()
        isRunning = false
    }

    private func loadFramework() -> UnsafeMutableRawPointer? {
        if let frameworkHandle { return frameworkHandle }
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        frameworkHandle = dlopen(path, RTLD_NOW)
        return frameworkHandle
    }

    private static let contactCallback: ContactCallback = { _, rawTouches, count, _, _ in
        MultitouchMonitor.lock.lock()
        let instance = MultitouchMonitor.activeInstance
        MultitouchMonitor.lock.unlock()
        guard let instance, let rawTouches, count > 0 else { return 0 }
        instance.handleTouches(rawTouches: rawTouches, count: Int(count))
        return 0
    }

    private func handleTouches(rawTouches: UnsafeMutableRawPointer, count: Int) {
        let touches = rawTouches.assumingMemoryBound(to: MTTouch.self)
        var activeCount = 0
        var sumX = 0.0
        var sumY = 0.0

        for i in 0..<count {
            let touch = touches[i]
            // MTTouchState: 3 = MakeTouch, 4 = Touching
            if touch.state == 3 || touch.state == 4 {
                activeCount += 1
                sumX += Double(touch.normalized.position.x)
                sumY += Double(touch.normalized.position.y)
            }
        }

        let now = ProcessInfo.processInfo.systemUptime
        stateLock.lock()
        guard isEnabled else {
            stateLock.unlock()
            return
        }
        let cx = activeCount > 0 ? (sumX / Double(activeCount)) : 0
        let cy = activeCount > 0 ? (sumY / Double(activeCount)) : 0
        let output = recognizer.process(fingerCount: activeCount, centroidX: cx, centroidY: cy, timestamp: now)
        stateLock.unlock()

        if output.shouldSuppressPointer {
            onPointerSuppression?(now + 0.14)
        }
        if let trigger = output.triggered {
            logger.notice("Trackpad gesture triggered: \(trigger.rawValue, privacy: .public)")
            onGestureTriggered?(trigger)
        }
    }
}
