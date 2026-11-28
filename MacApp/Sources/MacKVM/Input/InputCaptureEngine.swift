import CoreGraphics
import Foundation
import os

public final class InputCaptureEngine: @unchecked Sendable {
    public var onToggleTriggered: (() -> Void)?

    private let logger = Logger(subsystem: "com.mackvm.controller", category: "InputCapture")
    private let translator: HIDTranslator
    private let toggleDetector = ToggleDetector()
    private let lock = NSLock()

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isRemoteActive = false
    private var lockPoint = CGPoint(x: 500, y: 500)
    private var suppressPointerUntil: TimeInterval = 0

    public func suppressPointer(until uptime: TimeInterval) {
        lock.lock()
        if uptime > suppressPointerUntil {
            suppressPointerUntil = uptime
        }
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

    /// Installs a passive event tap so the toggle shortcut works from Local Mode as well.
    @discardableResult
    public func ensureEventTapInstalled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if eventTap != nil { return true }

        let eventTypes: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .mouseMoved,
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
            .scrollWheel
        ]
        let gestureRawTypes: [UInt32] = [19, 20, 29, 30, 31, 37]
        let baseMask = eventTypes.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let mask = gestureRawTypes.reduce(baseMask) { $0 | (CGEventMask(1) << UInt64($1)) }

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: InputCaptureEngine.tapCallback,
            userInfo: userInfo
        ) else {
            logger.error("Failed to create CGEventTap; verify Accessibility & Input Monitoring permissions.")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        logger.notice("CGEventTap installed successfully.")
        return true
    }

    public func startCapture() -> Bool {
        guard ensureEventTapInstalled() else { return false }
        let currentPos = CGEvent(source: nil)?.location ?? CGPoint(x: 500, y: 500)
        lock.lock()
        let alreadyActive = isRemoteActive
        isRemoteActive = true
        lockPoint = currentPos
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
        eventTap = nil
        runLoopSource = nil
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let engine = Unmanaged<InputCaptureEngine>.fromOpaque(userInfo).takeUnretainedValue()
        return engine.handleTapEvent(type: type, event: event)
    }

    private func handleTapEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Always evaluate toggle/escape trigger BEFORE swallowing any event.
        if evaluateToggleIfNeeded(type: type, event: event) {
            logger.notice("Toggle shortcut triggered.")
            onToggleTriggered?()
            return type == .flagsChanged ? Unmanaged.passUnretained(event) : nil
        }

        lock.lock()
        let active = isRemoteActive
        lock.unlock()

        guard active else {
            return Unmanaged.passUnretained(event)
        }

        forwardEventToTranslator(type: type, event: event)
        return nil
    }

    private func evaluateToggleIfNeeded(type: CGEventType, event: CGEvent) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))

        let kind: ToggleEventKind
        switch type {
        case .keyDown:
            kind = .keyDown(keyCode: keyCode, flags: event.flags)
        case .flagsChanged:
            kind = .flagsChanged(keyCode: keyCode, flags: event.flags)
        default:
            return false
        }

        lock.lock()
        let triggered = toggleDetector.process(kind, timestamp: now)
        lock.unlock()
        return triggered
    }

    private func forwardEventToTranslator(type: CGEventType, event: CGEvent) {
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            lock.lock()
            let suppressed = ProcessInfo.processInfo.systemUptime < suppressPointerUntil
            let anchor = lockPoint
            lock.unlock()
            if suppressed {
                CGWarpMouseCursorPosition(anchor)
                return
            }
            let dx = event.getDoubleValueField(.mouseEventDeltaX)
            let dy = event.getDoubleValueField(.mouseEventDeltaY)
            if dx != 0 || dy != 0 {
                translator.handleMouseMove(dx: dx, dy: dy)
                let loc = event.location
                if abs(loc.x - anchor.x) > 1.0 || abs(loc.y - anchor.y) > 1.0 {
                    CGAssociateMouseAndMouseCursorPosition(0)
                    CGWarpMouseCursorPosition(anchor)
                }
            }
        case .leftMouseDown:
            translator.handleMouseButton(.left, isDown: true)
        case .leftMouseUp:
            translator.handleMouseButton(.left, isDown: false)
        case .rightMouseDown:
            translator.handleMouseButton(.right, isDown: true)
        case .rightMouseUp:
            translator.handleMouseButton(.right, isDown: false)
        case .otherMouseDown, .otherMouseUp:
            let btnNum = event.getIntegerValueField(.mouseEventButtonNumber)
            let button: MouseButtons = btnNum == 2 ? .middle : (btnNum == 3 ? .back : .forward)
            translator.handleMouseButton(button, isDown: type == .otherMouseDown)
        case .scrollWheel:
            lock.lock()
            let suppressed = ProcessInfo.processInfo.systemUptime < suppressPointerUntil
            lock.unlock()
            if suppressed { return }
            let scrollY = event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
            translator.handleScroll(deltaY: scrollY)
        case .keyDown, .keyUp:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            translator.handleKeyEvent(keyCode: keyCode, isDown: type == .keyDown, flags: event.flags)
        case .flagsChanged:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            translator.handleFlagsChanged(keyCode: keyCode, flags: event.flags)
        default:
            break
        }
    }
}
