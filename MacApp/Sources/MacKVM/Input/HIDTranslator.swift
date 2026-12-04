import CoreGraphics
import Foundation

public final class HIDTranslator: @unchecked Sendable {
    public var packetSender: (@Sendable (Data) -> Void)?
    public var onInputRateUpdated: ((_ hz: Int) -> Void)?

    private let lock = NSLock()
    private var sensitivity: Double = 1.2
    private var scrollSensitivity: Double = 1.0
    private var invertScroll: Bool = false
    private var modifierMapping = ModifierMappingConfig()

    private var pendingDX: Double = 0
    private var pendingDY: Double = 0
    private var pendingScroll: Double = 0
    private var currentButtons: MouseButtons = []
    private var lastModifiers: HIDModifiers = []

    private let phaseLockEnabled: Bool
    private var pacerActive = false
    private var idleTicks = 0
    private var moveCountInWindow = 0
    private var rateWindowStart = ProcessInfo.processInfo.systemUptime

    public static let coalesceIntervalUs: Int = 2500

    private let coalesceQueue = DispatchQueue(label: "com.mackvm.coalesce", qos: .userInteractive)
    private var coalesceTimer: DispatchSourceTimer?

    public init(startTimer: Bool = true) {
        self.phaseLockEnabled = startTimer
    }

    deinit {
        coalesceTimer?.cancel()
    }

    public func updateConfig(
        sensitivity: Double,
        scrollSensitivity: Double,
        invertScroll: Bool,
        modifierMapping: ModifierMappingConfig
    ) {
        lock.lock()
        self.sensitivity = sensitivity
        self.scrollSensitivity = scrollSensitivity
        self.invertScroll = invertScroll
        self.modifierMapping = modifierMapping
        lock.unlock()
    }

    public func handleMouseMove(dx: Double, dy: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        var immediatePacket: Data?
        var shouldArmPacer = false
        var reportedHz: Int?

        lock.lock()
        pendingDX += dx * sensitivity
        pendingDY += dy * sensitivity
        moveCountInWindow += 1
        if (now - rateWindowStart) >= 1.0 {
            reportedHz = Int((Double(moveCountInWindow) / (now - rateWindowStart)).rounded())
            moveCountInWindow = 0
            rateWindowStart = now
        }

        if phaseLockEnabled && !pacerActive {
            (immediatePacket, shouldArmPacer) = dequeueImmediateLocked()
        }
        lock.unlock()

        if let reportedHz {
            onInputRateUpdated?(reportedHz)
        }
        if let immediatePacket {
            sendPacket(immediatePacket)
        }
        if shouldArmPacer {
            schedulePhaseLockedPacer()
        }
    }

    public func handleScroll(deltaY: Double) {
        var immediatePacket: Data?
        var shouldArmPacer = false
        lock.lock()
        let sign = invertScroll ? -1.0 : 1.0
        pendingScroll += deltaY * scrollSensitivity * sign
        if phaseLockEnabled && !pacerActive {
            (immediatePacket, shouldArmPacer) = dequeueImmediateLocked()
        }
        lock.unlock()
        if let immediatePacket {
            sendPacket(immediatePacket)
        }
        if shouldArmPacer {
            schedulePhaseLockedPacer()
        }
    }

    public func handleMouseButton(_ button: MouseButtons, isDown: Bool) {
        lock.lock()
        if isDown {
            currentButtons.insert(button)
        } else {
            currentButtons.remove(button)
        }
        let buttons = currentButtons
        let dx = extractClamped(&pendingDX)
        let dy = extractClamped(&pendingDY)
        let scroll = extractClamped(&pendingScroll)
        lock.unlock()

        sendPacket(KVMPacket.mouse(buttons: buttons, dx: dx, dy: dy, scroll: scroll))
    }

    public func handleKeyEvent(keyCode: UInt16, isDown: Bool, flags: CGEventFlags) {
        guard let usageID = HIDUsageTable.usageID(for: keyCode) else { return }
        lock.lock()
        let mods = translateModifiers(flags: flags, mapping: modifierMapping)
        lastModifiers = mods
        lock.unlock()

        sendPacket(KVMPacket.keyboard(isDown: isDown, usageID: usageID, modifiers: mods))
    }

    public func handleFlagsChanged(keyCode: UInt16, flags: CGEventFlags) {
        lock.lock()
        let newMods = translateModifiers(flags: flags, mapping: modifierMapping)
        let changed = newMods != lastModifiers
        lastModifiers = newMods
        let usage = modifierMapping.modifierUsage(for: keyCode, activeModifiers: newMods)
        lock.unlock()

        guard changed, let (usageID, isDown) = usage else { return }
        sendPacket(KVMPacket.keyboard(isDown: isDown, usageID: usageID, modifiers: newMods))
    }

    public func flushCoalescedMouseDelta() {
        lock.lock()
        let dx = extractClamped(&pendingDX)
        let dy = extractClamped(&pendingDY)
        let scroll = extractClamped(&pendingScroll)
        let buttons = currentButtons
        let hasDelta = dx != 0 || dy != 0 || scroll != 0
        if hasDelta {
            idleTicks = 0
        } else if phaseLockEnabled {
            idleTicks += 1
            if idleTicks >= 3 {
                pacerActive = false
                coalesceTimer?.cancel()
                coalesceTimer = nil
            }
        }
        lock.unlock()

        guard hasDelta else { return }
        sendPacket(KVMPacket.mouse(buttons: buttons, dx: dx, dy: dy, scroll: scroll))
    }

    public func sendShortcutMacro(modifiers: HIDModifiers, usageID: UInt8) {
        sendPacket(KVMPacket.keyboard(isDown: true, usageID: usageID, modifiers: modifiers))
        coalesceQueue.asyncAfter(deadline: .now() + .milliseconds(25)) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let restoreMods = self.lastModifiers
            self.lock.unlock()
            self.sendPacket(KVMPacket.keyboard(isDown: false, usageID: usageID, modifiers: restoreMods))
        }
    }

    public func resetAndReleaseAll() {
        lock.lock()
        pendingDX = 0
        pendingDY = 0
        pendingScroll = 0
        currentButtons = []
        lastModifiers = []
        pacerActive = false
        idleTicks = 0
        moveCountInWindow = 0
        coalesceTimer?.cancel()
        coalesceTimer = nil
        lock.unlock()

        onInputRateUpdated?(0)
        sendPacket(KVMPacket.releaseAll())
    }

    public func translateModifiers(flags: CGEventFlags, mapping: ModifierMappingConfig) -> HIDModifiers {
        var result: HIDModifiers = []
        if flags.contains(.maskShift) { result.insert(.leftShift) }
        if flags.contains(.maskCommand) { result.insert(mapping.commandTarget.hidModifier(isRightSide: false)) }
        if flags.contains(.maskControl) { result.insert(mapping.controlTarget.hidModifier(isRightSide: false)) }
        if flags.contains(.maskAlternate) { result.insert(mapping.optionTarget.hidModifier(isRightSide: false)) }
        return result
    }

    private func extractClamped(_ accumulator: inout Double) -> Int8 {
        let integerPart = Int(accumulator.rounded(.towardZero))
        guard integerPart != 0 else { return 0 }
        let clamped = KVMPacket.clampInt8(integerPart)
        accumulator -= Double(clamped)
        return clamped
    }

    private func dequeueImmediateLocked() -> (Data?, Bool) {
        let outDX = extractClamped(&pendingDX)
        let outDY = extractClamped(&pendingDY)
        let outScroll = extractClamped(&pendingScroll)
        guard outDX != 0 || outDY != 0 || outScroll != 0 else { return (nil, false) }
        pacerActive = true
        idleTicks = 0
        return (KVMPacket.mouse(buttons: currentButtons, dx: outDX, dy: outDY, scroll: outScroll), true)
    }

    private func schedulePhaseLockedPacer() {
        coalesceQueue.async { [weak self] in
            guard let self else { return }
            self.coalesceTimer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: self.coalesceQueue)
            timer.schedule(
                deadline: .now() + .microseconds(Self.coalesceIntervalUs),
                repeating: .microseconds(Self.coalesceIntervalUs),
                leeway: .microseconds(150)
            )
            timer.setEventHandler { [weak self] in
                self?.flushCoalescedMouseDelta()
            }
            timer.resume()
            self.coalesceTimer = timer
        }
    }

    private func sendPacket(_ data: Data) {
        packetSender?(data)
    }
}
