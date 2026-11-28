import Foundation

public enum KVMPacketOpcode: UInt8, Sendable {
    case mouseEvent = 0x01
    case keyboardEvent = 0x02
    case releaseAll = 0x03
    case heartbeatPing = 0x04
    case statusPong = 0x05
    case keepAwakeConfig = 0x06
    case setTransportMode = 0x07
}

public struct MouseButtons: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let left = MouseButtons(rawValue: 1 << 0)
    public static let right = MouseButtons(rawValue: 1 << 1)
    public static let middle = MouseButtons(rawValue: 1 << 2)
    public static let back = MouseButtons(rawValue: 1 << 3)
    public static let forward = MouseButtons(rawValue: 1 << 4)
}

public struct HIDModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let leftCtrl = HIDModifiers(rawValue: 1 << 0)
    public static let leftShift = HIDModifiers(rawValue: 1 << 1)
    public static let leftAlt = HIDModifiers(rawValue: 1 << 2)
    public static let leftGUI = HIDModifiers(rawValue: 1 << 3)
    public static let rightCtrl = HIDModifiers(rawValue: 1 << 4)
    public static let rightShift = HIDModifiers(rawValue: 1 << 5)
    public static let rightAlt = HIDModifiers(rawValue: 1 << 6)
    public static let rightGUI = HIDModifiers(rawValue: 1 << 7)
}

public struct StatusPong: Equatable, Sendable {
    public let sequenceID: UInt8
    public let bleConnected: Bool
    public let keepAwakeArmed: Bool
    public let bleIntervalUnits: UInt8

    public var bleIntervalMs: Double? {
        bleIntervalUnits > 0 ? Double(bleIntervalUnits) * 1.25 : nil
    }

    public var bleRateHz: Int? {
        guard let ms = bleIntervalMs, ms > 0 else { return nil }
        return Int((1000.0 / ms).rounded())
    }

    public init(
        sequenceID: UInt8,
        bleConnected: Bool,
        keepAwakeArmed: Bool,
        bleIntervalUnits: UInt8 = 0
    ) {
        self.sequenceID = sequenceID
        self.bleConnected = bleConnected
        self.keepAwakeArmed = keepAwakeArmed
        self.bleIntervalUnits = bleIntervalUnits
    }
}

public enum KVMPacket {
    public static let packetLength = 5
    public static let defaultPort: UInt16 = 4210

    public static func clampInt8(_ value: Int) -> Int8 {
        Int8(max(-127, min(127, value)))
    }

    public static func mouse(
        buttons: MouseButtons,
        dx: Int8,
        dy: Int8,
        scroll: Int8
    ) -> Data {
        Data([
            KVMPacketOpcode.mouseEvent.rawValue,
            buttons.rawValue,
            UInt8(bitPattern: dx),
            UInt8(bitPattern: dy),
            UInt8(bitPattern: scroll)
        ])
    }

    public static func keyboard(
        isDown: Bool,
        usageID: UInt8,
        modifiers: HIDModifiers
    ) -> Data {
        Data([
            KVMPacketOpcode.keyboardEvent.rawValue,
            isDown ? 1 : 0,
            usageID,
            modifiers.rawValue,
            0x00
        ])
    }

    public static func releaseAll() -> Data {
        Data([KVMPacketOpcode.releaseAll.rawValue, 0x00, 0x00, 0x00, 0x00])
    }

    public static func heartbeatPing(sequenceID: UInt8) -> Data {
        Data([KVMPacketOpcode.heartbeatPing.rawValue, sequenceID, 0x00, 0x00, 0x00])
    }

    public static func keepAwakeConfig(enabled: Bool, maxIdleSeconds: UInt8) -> Data {
        Data([
            KVMPacketOpcode.keepAwakeConfig.rawValue,
            enabled ? 1 : 0,
            maxIdleSeconds,
            0x00,
            0x00
        ])
    }

    public static func setTransportMode(serialEnabled: Bool) -> Data {
        Data([
            KVMPacketOpcode.setTransportMode.rawValue,
            serialEnabled ? 1 : 0,
            0x00,
            0x00,
            0x00
        ])
    }

    public static func decodeStatusPong(_ data: Data) -> StatusPong? {
        guard data.count == packetLength else { return nil }
        let bytes = [UInt8](data)
        guard bytes[0] == KVMPacketOpcode.statusPong.rawValue else { return nil }
        return StatusPong(
            sequenceID: bytes[1],
            bleConnected: bytes[2] != 0,
            keepAwakeArmed: bytes[3] != 0,
            bleIntervalUnits: bytes[4]
        )
    }
}
