import Foundation

public enum GestureTrigger: String, CaseIterable, Identifiable, Codable, Sendable {
    case threeFingerLeft
    case threeFingerRight
    case threeFingerUp
    case threeFingerDown
    case fourFingerLeft
    case fourFingerRight
    case fourFingerUp
    case fourFingerDown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .threeFingerLeft: return "3-Finger Swipe Left"
        case .threeFingerRight: return "3-Finger Swipe Right"
        case .threeFingerUp: return "3-Finger Swipe Up"
        case .threeFingerDown: return "3-Finger Swipe Down"
        case .fourFingerLeft: return "4-Finger Swipe Left"
        case .fourFingerRight: return "4-Finger Swipe Right"
        case .fourFingerUp: return "4-Finger Swipe Up"
        case .fourFingerDown: return "4-Finger Swipe Down"
        }
    }
}

public struct GestureKeyOption: Identifiable, Hashable, Sendable {
    public let usageID: UInt8
    public let label: String
    public var id: UInt8 { usageID }

    public static let commonKeys: [GestureKeyOption] = [
        .init(usageID: 0x50, label: "← Left Arrow"),
        .init(usageID: 0x4F, label: "→ Right Arrow"),
        .init(usageID: 0x52, label: "↑ Up Arrow"),
        .init(usageID: 0x51, label: "↓ Down Arrow"),
        .init(usageID: 0x2B, label: "Tab"),
        .init(usageID: 0x29, label: "Escape"),
        .init(usageID: 0x2C, label: "Space"),
        .init(usageID: 0x28, label: "Enter"),
        .init(usageID: 0x4B, label: "Page Up"),
        .init(usageID: 0x4E, label: "Page Down"),
        .init(usageID: 0x4A, label: "Home"),
        .init(usageID: 0x4D, label: "End"),
        .init(usageID: 0x07, label: "D"),
        .init(usageID: 0x08, label: "E"),
        .init(usageID: 0x09, label: "F"),
        .init(usageID: 0x0F, label: "L"),
        .init(usageID: 0x15, label: "R"),
        .init(usageID: 0x17, label: "T"),
        .init(usageID: 0x1A, label: "W"),
        .init(usageID: 0x3D, label: "F4"),
        .init(usageID: 0x3E, label: "F5"),
        .init(usageID: 0x44, label: "F11")
    ]

    public static func label(for usageID: UInt8) -> String {
        commonKeys.first(where: { $0.usageID == usageID })?.label ?? String(format: "HID 0x%02X", usageID)
    }
}

public struct GestureShortcutAction: Equatable, Codable, Sendable {
    public var enabled: Bool
    public var modifiers: UInt8
    public var usageID: UInt8

    public init(enabled: Bool = true, modifiers: HIDModifiers = [], usageID: UInt8 = 0x50) {
        self.enabled = enabled
        self.modifiers = modifiers.rawValue
        self.usageID = usageID
    }

    public var hidModifiers: HIDModifiers {
        get { HIDModifiers(rawValue: modifiers) }
        set { modifiers = newValue.rawValue }
    }

    public var summary: String {
        guard enabled else { return "Disabled" }
        var parts: [String] = []
        let m = hidModifiers
        if m.contains(.leftGUI) { parts.append("Win") }
        if m.contains(.leftCtrl) { parts.append("Ctrl") }
        if m.contains(.leftAlt) { parts.append("Alt") }
        if m.contains(.leftShift) { parts.append("Shift") }
        parts.append(GestureKeyOption.label(for: usageID))
        return parts.joined(separator: " + ")
    }
}

public struct GestureConfig: Equatable, Codable, Sendable {
    public var enabled: Bool
    public var swipeThreshold: Double
    public var bindings: [String: GestureShortcutAction]

    public init(
        enabled: Bool = true,
        swipeThreshold: Double = 0.14,
        bindings: [String: GestureShortcutAction] = GestureConfig.defaultBindings()
    ) {
        self.enabled = enabled
        self.swipeThreshold = swipeThreshold
        self.bindings = bindings
    }

    public func action(for trigger: GestureTrigger) -> GestureShortcutAction {
        bindings[trigger.rawValue] ?? Self.defaultAction(for: trigger)
    }

    public mutating func setAction(_ action: GestureShortcutAction, for trigger: GestureTrigger) {
        bindings[trigger.rawValue] = action
    }

    public static func defaultBindings() -> [String: GestureShortcutAction] {
        var map: [String: GestureShortcutAction] = [:]
        for trigger in GestureTrigger.allCases {
            map[trigger.rawValue] = defaultAction(for: trigger)
        }
        return map
    }

    public static func defaultAction(for trigger: GestureTrigger) -> GestureShortcutAction {
        switch trigger {
        case .threeFingerLeft:
            return .init(modifiers: [.leftGUI, .leftCtrl], usageID: 0x50) // Win + Ctrl + Left
        case .threeFingerRight:
            return .init(modifiers: [.leftGUI, .leftCtrl], usageID: 0x4F) // Win + Ctrl + Right
        case .threeFingerUp:
            return .init(modifiers: [.leftGUI], usageID: 0x2B) // Win + Tab
        case .threeFingerDown:
            return .init(modifiers: [.leftGUI], usageID: 0x07) // Win + D
        case .fourFingerLeft:
            return .init(modifiers: [.leftAlt], usageID: 0x50) // Alt + Left
        case .fourFingerRight:
            return .init(modifiers: [.leftAlt], usageID: 0x4F) // Alt + Right
        case .fourFingerUp:
            return .init(modifiers: [.leftGUI], usageID: 0x52) // Win + Up
        case .fourFingerDown:
            return .init(modifiers: [.leftGUI], usageID: 0x51) // Win + Down
        }
    }
}
