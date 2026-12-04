import Foundation

public enum ToggleShortcut: String, CaseIterable, Identifiable, Codable, Sendable {
    case doubleRightOption
    case doubleFn
    case optionEsc
    case ctrlBacktick

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .doubleRightOption: return "Double-Tap Right Option (⌥⌥)"
        case .doubleFn: return "Double-Tap Fn (Globe)"
        case .optionEsc: return "Option + Esc (⌥⎋)"
        case .ctrlBacktick: return "Ctrl + ~ (Backtick)"
        }
    }

    public var shortBadge: String {
        switch self {
        case .doubleRightOption: return "⌥⌥"
        case .doubleFn: return "Fn×2"
        case .optionEsc: return "⌥⎋"
        case .ctrlBacktick: return "⌃`"
        }
    }

    public var hudReturnHint: String {
        switch self {
        case .doubleRightOption: return "Double-tap Right ⌥ to return"
        case .doubleFn: return "Double-tap Fn to return"
        case .optionEsc: return "Press ⌥⎋ to return"
        case .ctrlBacktick: return "Press ⌃` to return"
        }
    }
}

public enum KeepAwakePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case stealth45to110
    case frequent30to60
    case relaxed60to180

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stealth45to110: return "Stealth Random (45–110s)"
        case .frequent30to60: return "Frequent (30–60s)"
        case .relaxed60to180: return "Relaxed (60–180s)"
        }
    }

    public var maxIdleSeconds: UInt8 {
        switch self {
        case .stealth45to110: return 110
        case .frequent30to60: return 60
        case .relaxed60to180: return 180
        }
    }
}

public enum TransportMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case wifiUDP
    case usbSerial

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto (Prefer USB-C)"
        case .wifiUDP: return "Wi-Fi UDP (Port 4210)"
        case .usbSerial: return "USB-Serial (460800 baud)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .auto: return "Auto (USB-C)"
        case .wifiUDP: return "Wi-Fi UDP"
        case .usbSerial: return "USB-Serial"
        }
    }
}

public enum WindowsModifierTarget: String, CaseIterable, Identifiable, Codable, Sendable {
    case ctrl
    case win
    case alt
    case shift

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ctrl: return "Windows Ctrl"
        case .win: return "Windows Key (GUI)"
        case .alt: return "Windows Alt"
        case .shift: return "Windows Shift"
        }
    }

    public func hidModifier(isRightSide: Bool) -> HIDModifiers {
        switch (self, isRightSide) {
        case (.ctrl, false): return .leftCtrl
        case (.ctrl, true): return .rightCtrl
        case (.win, false): return .leftGUI
        case (.win, true): return .rightGUI
        case (.alt, false): return .leftAlt
        case (.alt, true): return .rightAlt
        case (.shift, false): return .leftShift
        case (.shift, true): return .rightShift
        }
    }
}

public struct ModifierMappingConfig: Equatable, Codable, Sendable {
    public var commandTarget: WindowsModifierTarget
    public var controlTarget: WindowsModifierTarget
    public var optionTarget: WindowsModifierTarget

    public init(
        commandTarget: WindowsModifierTarget = .ctrl,
        controlTarget: WindowsModifierTarget = .win,
        optionTarget: WindowsModifierTarget = .alt
    ) {
        self.commandTarget = commandTarget
        self.controlTarget = controlTarget
        self.optionTarget = optionTarget
    }

    public var isDefaultSwapEnabled: Bool {
        commandTarget == .ctrl && controlTarget == .win
    }

    public mutating func setSwapCmdCtrl(_ enabled: Bool) {
        if enabled {
            commandTarget = .ctrl
            controlTarget = .win
        } else {
            commandTarget = .win
            controlTarget = .ctrl
        }
    }

    public func modifierUsage(for keyCode: UInt16, activeModifiers: HIDModifiers) -> (UInt8, Bool)? {
        switch keyCode {
        case 0x38, 0x3C:
            return (0xE1, activeModifiers.contains(.leftShift))
        case 0x37, 0x36:
            let mod = commandTarget.hidModifier(isRightSide: false)
            return (hidUsage(for: commandTarget, isRight: keyCode == 0x36), activeModifiers.contains(mod))
        case 0x3B, 0x3E:
            let mod = controlTarget.hidModifier(isRightSide: false)
            return (hidUsage(for: controlTarget, isRight: keyCode == 0x3E), activeModifiers.contains(mod))
        case 0x3A, 0x3D:
            let mod = optionTarget.hidModifier(isRightSide: false)
            return (hidUsage(for: optionTarget, isRight: keyCode == 0x3D), activeModifiers.contains(mod))
        default:
            return nil
        }
    }

    private func hidUsage(for target: WindowsModifierTarget, isRight: Bool) -> UInt8 {
        switch (target, isRight) {
        case (.ctrl, false): return 0xE0
        case (.ctrl, true): return 0xE4
        case (.shift, false): return 0xE1
        case (.shift, true): return 0xE5
        case (.alt, false): return 0xE2
        case (.alt, true): return 0xE6
        case (.win, false): return 0xE3
        case (.win, true): return 0xE7
        }
    }
}

public struct DiscoveredDevice: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let host: String
    public let port: UInt16

    public init(id: String, name: String, host: String, port: UInt16) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
    }
}

extension UserDefaults {
    func setCodable<T: Encodable>(_ value: T, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        set(data, forKey: key)
    }

    func codable<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
