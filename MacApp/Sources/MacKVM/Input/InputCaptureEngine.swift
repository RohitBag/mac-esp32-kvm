import CoreGraphics
import Foundation
import os

public final class InputCaptureEngine: @unchecked Sendable {
    public var onToggleTriggered: (() -> Void)?

    let logger = Logger(subsystem: "com.mackvm.controller", category: "InputCapture")
    let translator: HIDTranslator
    let toggleDetector = ToggleDetector()
    let lock = NSLock()

    var eventTap: CFMachPort?
    var runLoopSource: CFRunLoopSource?
    var tapRunLoop: CFRunLoop?
    var tapThread: Thread?
    var isRemoteActive = false
    var lockPoint = CGPoint(x: 500, y: 500)
    var suppressPointerUntil: TimeInterval = 0
    var lastWarpTimestamp: TimeInterval = 0

    public func suppressPointer(until uptime: TimeInterval) {
        lock.lock()
        if uptime > suppressPointerUntil { suppressPointerUntil = uptime }
        lock.unlock()
    }

    public var isTapInstalled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return eventTap != nil
    }

    public init(translator: HIDTranslator) {
        self.translator = translator
    }

    deinit {
        stopCapture()
        teardownEventTap()
    }

    public func updateToggleShortcut(_ shortcut: ToggleShortcut) {
        lock.lock()
        toggleDetector.shortcut = shortcut
        toggleDetector.reset()
        lock.unlock()
    }

    /// Installs a passive event tap on a dedicated high-priority RunLoop thread.
    @discardableResult
    public func ensureEventTapInstalled() -> Bool {
        lock.lock()
        if eventTap != nil {
            lock.unlock()
            return true
        }
        lock.unlock()

        let eventTypes: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged, .mouseMoved,
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel
        ]
        let gestureRawTypes: [UInt32] = [19, 20, 29, 30, 31, 37]
        let baseMask = eventTypes.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let mask = gestureRawTypes.reduce(baseMask) { $0 | (CGEventMask(1) << UInt64($1)) }

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: InputCaptureEngine.tapCallback, userInfo: userInfo
        ) else {
            logger.error("Failed to create CGEventTap; verify Accessibility & Input Monitoring permissions.")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let runLoop = ensureTapRunLoop()

        lock.lock()
        if eventTap != nil {
            lock.unlock()
            CFMachPortInvalidate(tap)
            return true
        }
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        CFRunLoopWakeUp(runLoop)
        eventTap = tap
        runLoopSource = source
        lock.unlock()

        logger.notice("CGEventTap installed on dedicated userInteractive RunLoop.")
        return true
    }

    public func startCapture() -> Bool {
        guard ensureEventTapInstalled() else { return false }
        let currentPos = CGEvent(source: nil)?.location ?? CGPoint(x: 500, y: 500)
        lock.lock()
        let alreadyActive = isRemoteActive
        isRemoteActive = true
        lockPoint = currentPos
        lastWarpTimestamp = ProcessInfo.processInfo.systemUptime
        toggleDetector.reset()
        lock.unlock()

        if !alreadyActive {
            CGAssociateMouseAndMouseCursorPosition(0)
            CGWarpMouseCursorPosition(currentPos)
            CGDisplayHideCursor(CGMainDisplayID())
        }
        return true
    }

    public func stopCapture() {
        lock.lock()
        let wasActive = isRemoteActive
        isRemoteActive = false
        toggleDetector.reset()
        lock.unlock()

        if wasActive {
            CGAssociateMouseAndMouseCursorPosition(1)
            CGDisplayShowCursor(CGMainDisplayID())
        }
    }

    public func teardownEventTap() {
        lock.lock()
        let tap = eventTap
        let source = runLoopSource
        let rl = tapRunLoop
        eventTap = nil
        runLoopSource = nil
        tapRunLoop = nil
        tapThread = nil
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let rl, let source {
            CFRunLoopRemoveSource(rl, source, .commonModes)
        }
        if let rl {
            CFRunLoopStop(rl)
        }
    }

    private func ensureTapRunLoop() -> CFRunLoop {
        lock.lock()
        if let rl = tapRunLoop {
            lock.unlock()
            return rl
        }
        lock.unlock()

        let ready = DispatchSemaphore(value: 0)
        var createdLoop: CFRunLoop?
        let thread = Thread {
            let rl = CFRunLoopGetCurrent()
            var ctx = CFRunLoopSourceContext()
            if let keepAlive = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &ctx) {
                CFRunLoopAddSource(rl, keepAlive, .commonModes)
            }
            createdLoop = rl
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "com.mackvm.eventtap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()

        lock.lock()
        if tapRunLoop == nil {
            tapRunLoop = createdLoop
            tapThread = thread
        }
        let rl = tapRunLoop!
        lock.unlock()
        return rl
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let engine = Unmanaged<InputCaptureEngine>.fromOpaque(userInfo).takeUnretainedValue()
        return engine.handleTapEvent(type: type, event: event)
    }
}
