import CoreGraphics
import Foundation

extension InputCaptureEngine {
    func handleTapEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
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
        guard active else { return Unmanaged.passUnretained(event) }

        forwardEventToTranslator(type: type, event: event)
        return nil
    }

    private func evaluateToggleIfNeeded(type: CGEventType, event: CGEvent) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let kind: ToggleEventKind
        switch type {
        case .keyDown: kind = .keyDown(keyCode: keyCode, flags: event.flags)
        case .flagsChanged: kind = .flagsChanged(keyCode: keyCode, flags: event.flags)
        default: return false
        }
        lock.lock()
        let triggered = toggleDetector.process(kind, timestamp: now)
        lock.unlock()
        return triggered
    }

    private func forwardEventToTranslator(type: CGEventType, event: CGEvent) {
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let now = ProcessInfo.processInfo.systemUptime
            lock.lock()
            let suppressed = now < suppressPointerUntil
            let anchor = lockPoint
            let canWarp = (now - lastWarpTimestamp) >= 0.05
            lock.unlock()
            if suppressed {
                if canWarp { warpCursor(to: anchor, at: now) }
                return
            }
            let dx = event.getDoubleValueField(.mouseEventDeltaX)
            let dy = event.getDoubleValueField(.mouseEventDeltaY)
            if dx != 0 || dy != 0 {
                translator.handleMouseMove(dx: dx, dy: dy)
                if canWarp {
                    let loc = event.location
                    if abs(loc.x - anchor.x) > 2.0 || abs(loc.y - anchor.y) > 2.0 {
                        warpCursor(to: anchor, at: now)
                    }
                }
            }
        case .leftMouseDown: translator.handleMouseButton(.left, isDown: true)
        case .leftMouseUp: translator.handleMouseButton(.left, isDown: false)
        case .rightMouseDown: translator.handleMouseButton(.right, isDown: true)
        case .rightMouseUp: translator.handleMouseButton(.right, isDown: false)
        case .otherMouseDown, .otherMouseUp:
            let btnNum = event.getIntegerValueField(.mouseEventButtonNumber)
            let button: MouseButtons = btnNum == 2 ? .middle : (btnNum == 3 ? .back : .forward)
            translator.handleMouseButton(button, isDown: type == .otherMouseDown)
        case .scrollWheel:
            lock.lock()
            let suppressed = ProcessInfo.processInfo.systemUptime < suppressPointerUntil
            lock.unlock()
            if suppressed { return }
            translator.handleScroll(deltaY: event.getDoubleValueField(.scrollWheelEventDeltaAxis1))
        case .keyDown, .keyUp:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            translator.handleKeyEvent(keyCode: keyCode, isDown: type == .keyDown, flags: event.flags)
        case .flagsChanged:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            translator.handleFlagsChanged(keyCode: keyCode, flags: event.flags)
        default: break
        }
    }

    private func warpCursor(to anchor: CGPoint, at timestamp: TimeInterval) {
        lock.lock()
        lastWarpTimestamp = timestamp
        lock.unlock()
        CGWarpMouseCursorPosition(anchor)
    }
}
