import CoreGraphics
import Foundation

public enum ToggleEventKind: Sendable {
    case keyDown(keyCode: UInt16, flags: CGEventFlags)
    case flagsChanged(keyCode: UInt16, flags: CGEventFlags)
}

public final class ToggleDetector {
    public var shortcut: ToggleShortcut
    public let doubleTapWindow: TimeInterval

    private var lastTapTime: TimeInterval?
    private var wasRightOptionDown = false
    private var wasFnDown = false

    public init(
        shortcut: ToggleShortcut = .doubleRightOption,
        doubleTapWindow: TimeInterval = 0.45
    ) {
        self.shortcut = shortcut
        self.doubleTapWindow = doubleTapWindow
    }

    public func reset() {
        lastTapTime = nil
        wasRightOptionDown = false
        wasFnDown = false
    }

    /// Evaluates an incoming event before swallowing. Returns true when the toggle shortcut fires.
    public func process(_ event: ToggleEventKind, timestamp: TimeInterval) -> Bool {
        switch (shortcut, event) {
        case (.doubleRightOption, .flagsChanged(let keyCode, let flags)):
            return handleDoubleTapModifier(
                keyCode: keyCode,
                expectedKeyCode: 0x3D, // Right Option
                isModifierActive: flags.contains(.maskAlternate),
                wasDown: &wasRightOptionDown,
                timestamp: timestamp
            )

        case (.doubleFn, .flagsChanged(let keyCode, let flags)):
            return handleDoubleTapModifier(
                keyCode: keyCode,
                expectedKeyCode: 0x3F, // Fn / Globe
                isModifierActive: flags.contains(.maskSecondaryFn),
                wasDown: &wasFnDown,
                timestamp: timestamp
            )

        case (.doubleRightOption, .keyDown), (.doubleFn, .keyDown):
            // Any intervening key cancels a pending double-tap sequence.
            lastTapTime = nil
            return false

        case (.optionEsc, .keyDown(let keyCode, let flags)):
            let cleanOption = flags.contains(.maskAlternate)
                && !flags.contains(.maskCommand)
                && !flags.contains(.maskControl)
            return keyCode == 0x35 && cleanOption

        case (.ctrlBacktick, .keyDown(let keyCode, let flags)):
            let cleanCtrl = flags.contains(.maskControl)
                && !flags.contains(.maskCommand)
                && !flags.contains(.maskAlternate)
            return keyCode == 0x32 && cleanCtrl

        default:
            return false
        }
    }

    private func handleDoubleTapModifier(
        keyCode: UInt16,
        expectedKeyCode: UInt16,
        isModifierActive: Bool,
        wasDown: inout Bool,
        timestamp: TimeInterval
    ) -> Bool {
        guard keyCode == expectedKeyCode else {
            lastTapTime = nil
            return false
        }

        defer { wasDown = isModifierActive }

        // Only trigger on the press edge (up -> down).
        guard isModifierActive && !wasDown else {
            return false
        }

        if let previous = lastTapTime, (timestamp - previous) <= doubleTapWindow {
            lastTapTime = nil
            return true
        } else {
            lastTapTime = timestamp
            return false
        }
    }
}
