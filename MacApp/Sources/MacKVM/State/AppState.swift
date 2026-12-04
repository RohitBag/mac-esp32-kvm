import AppKit
import Combine
import Foundation

@MainActor
public final class AppState: ObservableObject {
    // Live Runtime State
    @Published public var isRemoteActive = false
    @Published public var esp32Reachable = false
    @Published public var bleConnected = false
    @Published public var bleRateLabel: String?
    @Published public var keepAwakeArmed = false
    @Published public var latencyMs: Int?
    @Published public var inputRateHz = 0
    @Published public var discoveredDevices: [DiscoveredDevice] = []
    @Published public var availableSerialPorts: [String] = []
    @Published public var activeTransportIsSerial = false
    @Published public var activeEndpointLabel = "esp32-kvm.local:4210"
    @Published public var lastErrorMessage: String?

    // Permissions
    @Published public var accessibilityGranted = false
    @Published public var inputMonitoringGranted = false

    // Persisted Settings
    @Published public var manualHost: String { didSet { save("manualHost", manualHost); reconfigureTransport() } }
    @Published public var port: Int { didSet { save("port", port); reconfigureTransport() } }
    @Published public var useManualHost: Bool { didSet { save("useManualHost", useManualHost); reconfigureTransport() } }
    @Published public var transportMode: TransportMode {
        didSet {
            save("transportMode", transportMode.rawValue)
            if isInitialized && oldValue != transportMode {
                handleTransportModeChange(from: oldValue, to: transportMode)
            }
        }
    }
    @Published public var serialPortPath: String { didSet { save("serialPortPath", serialPortPath); reconfigureTransport() } }
    @Published public var keepAwakeEnabled: Bool { didSet { save("keepAwakeEnabled", keepAwakeEnabled); sendKeepAwakeConfig() } }
    @Published public var keepAwakePreset: KeepAwakePreset { didSet { save("keepAwakePreset", keepAwakePreset.rawValue); sendKeepAwakeConfig() } }
    @Published public var toggleShortcut: ToggleShortcut { didSet { save("toggleShortcut", toggleShortcut.rawValue); syncCaptureConfig() } }
    @Published public var sensitivity: Double { didSet { save("sensitivity", sensitivity); syncTranslatorConfig() } }
    @Published public var scrollSensitivity: Double { didSet { save("scrollSensitivity", scrollSensitivity); syncTranslatorConfig() } }
    @Published public var invertScroll: Bool { didSet { save("invertScroll", invertScroll); syncTranslatorConfig() } }
    @Published public var modifierMapping: ModifierMappingConfig { didSet { saveCodable("modifierMapping", modifierMapping); syncTranslatorConfig() } }
    @Published public var gestureConfig: GestureConfig { didSet { saveCodable("gestureConfig", gestureConfig); syncGestureConfig() } }
    @Published public var showActiveBorderOverlay: Bool { didSet { save("showActiveBorderOverlay", showActiveBorderOverlay); updateHUD() } }

    public var swapCmdCtrl: Bool {
        get { modifierMapping.isDefaultSwapEnabled }
        set { modifierMapping.setSwapCmdCtrl(newValue) }
    }

    let defaults: UserDefaults
    var isInitialized = false
    private var permissionMonitorTask: Task<Void, Never>?

    // Subsystems wired after init
    public let translator = HIDTranslator()
    public lazy var captureEngine = InputCaptureEngine(translator: translator)
    public let networkTransport = NetworkTransport()
    public let discoveryService = DiscoveryService()
    public let serialTransport = USBSerialTransport()
    public let serialMonitor = USBSerialMonitor()
    public let hudController = ActiveHUDController()
    public let multitouchMonitor = MultitouchMonitor()

    public init(defaults: UserDefaults = .standard, initialPorts: [String]? = nil) {
        self.defaults = defaults
        let detectedPorts = initialPorts ?? USBSerialTransport.availableSerialPorts()
        self.availableSerialPorts = detectedPorts
        self.manualHost = defaults.string(forKey: "manualHost") ?? "esp32-kvm.local"
        let savedPort = defaults.integer(forKey: "port")
        self.port = savedPort > 0 ? savedPort : Int(KVMPacket.defaultPort)
        self.useManualHost = defaults.bool(forKey: "useManualHost")
        self.transportMode = TransportMode(rawValue: defaults.string(forKey: "transportMode") ?? "") ?? .auto
        self.serialPortPath = defaults.string(forKey: "serialPortPath")
            ?? detectedPorts.first
            ?? "/dev/cu.usbserial-110"
        self.keepAwakeEnabled = defaults.object(forKey: "keepAwakeEnabled") as? Bool ?? true
        self.keepAwakePreset = KeepAwakePreset(rawValue: defaults.string(forKey: "keepAwakePreset") ?? "") ?? .stealth45to110
        self.toggleShortcut = ToggleShortcut(rawValue: defaults.string(forKey: "toggleShortcut") ?? "") ?? .doubleRightOption
        let savedSens = defaults.double(forKey: "sensitivity")
        self.sensitivity = savedSens > 0 ? savedSens : 1.2
        let savedScroll = defaults.double(forKey: "scrollSensitivity")
        self.scrollSensitivity = savedScroll > 0 ? savedScroll : 1.0
        self.invertScroll = defaults.bool(forKey: "invertScroll")
        self.modifierMapping = defaults.codable(ModifierMappingConfig.self, forKey: "modifierMapping") ?? ModifierMappingConfig()
        self.gestureConfig = defaults.codable(GestureConfig.self, forKey: "gestureConfig") ?? GestureConfig()
        self.showActiveBorderOverlay = defaults.object(forKey: "showActiveBorderOverlay") as? Bool ?? true

        isInitialized = true
        wireSubsystems()
        refreshPermissions()
    }

    public func startServices() {
        syncTranslatorConfig()
        syncCaptureConfig()
        syncGestureConfig()
        discoveryService.start()
        serialMonitor.start()
        reconfigureTransport()
        startPermissionMonitorIfNeeded()
    }

    public func toggleRemoteMode() {
        setRemoteActive(!isRemoteActive)
    }

    public func setRemoteActive(_ active: Bool) {
        if active {
            refreshPermissions()
            guard accessibilityGranted && inputMonitoringGranted else {
                lastErrorMessage = "Grant Accessibility & Input Monitoring permissions in Settings."
                return
            }
            if captureEngine.startCapture() {
                lastErrorMessage = nil
                isRemoteActive = true
                multitouchMonitor.start()
            } else {
                lastErrorMessage = "Failed to start CGEventTap. Verify Accessibility permission."
                isRemoteActive = false
            }
        } else {
            multitouchMonitor.stop()
            captureEngine.stopCapture()
            translator.resetAndReleaseAll()
            isRemoteActive = false
        }
        updateHUD()
    }

    public func releaseAllOnResignActive() { if !isRemoteActive { translator.resetAndReleaseAll() } }

    public func sendKeepAwakeConfig() {
        guard isInitialized else { return }
        translator.packetSender?(KVMPacket.keepAwakeConfig(enabled: keepAwakeEnabled, maxIdleSeconds: keepAwakePreset.maxIdleSeconds))
    }

    public func refreshPermissions() {
        let ax = PermissionsManager.isAccessibilityGranted()
        let im = PermissionsManager.isInputMonitoringGranted()
        if accessibilityGranted != ax { accessibilityGranted = ax }
        if inputMonitoringGranted != im { inputMonitoringGranted = im }
        if ax && im { captureEngine.ensureEventTapInstalled() }
    }

    private func startPermissionMonitorIfNeeded() {
        guard permissionMonitorTask == nil, !captureEngine.isTapInstalled else { return }
        permissionMonitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self else { return }
                self.refreshPermissions()
                if self.captureEngine.isTapInstalled { self.permissionMonitorTask = nil; return }
            }
        }
    }

    private func wireSubsystems() {
        translator.packetSender = { [networkTransport] data in networkTransport.send(data) }
        translator.onInputRateUpdated = { [weak self] hz in
            Task { @MainActor [weak self] in
                if self?.inputRateHz != hz { self?.inputRateHz = hz }
            }
        }
        captureEngine.onToggleTriggered = { [weak self] in
            Task { @MainActor [weak self] in self?.toggleRemoteMode() }
        }
        multitouchMonitor.onPointerSuppression = { [captureEngine] until in
            captureEngine.suppressPointer(until: until)
        }
        multitouchMonitor.onGestureTriggered = { [weak self] trigger in
            Task { @MainActor [weak self] in
                guard let self, self.isRemoteActive else { return }
                let action = self.gestureConfig.action(for: trigger)
                if action.enabled {
                    self.translator.sendShortcutMacro(modifiers: action.hidModifiers, usageID: action.usageID)
                }
            }
        }
        let statusHandler: @Sendable (Bool, Int?, StatusPong?) -> Void = { [weak self] reachable, rttMs, pong in
            Task { @MainActor [weak self] in self?.applyStatusUpdate(reachable: reachable, rttMs: rttMs, pong: pong) }
        }
        networkTransport.onStatusUpdate = statusHandler
        serialTransport.onStatusUpdate = statusHandler
        serialMonitor.onPortsChanged = { [weak self] ports in
            Task { @MainActor [weak self] in self?.handleSerialPortsChanged(ports) }
        }
        discoveryService.onDevicesChanged = { [weak self] devices in
            Task { @MainActor [weak self] in
                self?.discoveredDevices = devices
                if self?.useManualHost == false && self?.activeTransportIsSerial == false {
                    self?.reconfigureTransport()
                }
            }
        }
    }

    private func applyStatusUpdate(reachable: Bool, rttMs: Int?, pong: StatusPong?) {
        let wasReachable = esp32Reachable
        if esp32Reachable != reachable { esp32Reachable = reachable }
        if latencyMs != rttMs { latencyMs = rttMs }
        if let pong {
            if bleConnected != pong.bleConnected { bleConnected = pong.bleConnected }
            if keepAwakeArmed != pong.keepAwakeArmed { keepAwakeArmed = pong.keepAwakeArmed }
            let newLabel: String? = (pong.bleConnected && pong.bleIntervalMs != nil && pong.bleRateHz != nil)
                ? String(format: "%.1fms • %dHz", pong.bleIntervalMs!, pong.bleRateHz!)
                : nil
            if bleRateLabel != newLabel { bleRateLabel = newLabel }
        } else if !reachable {
            if bleConnected { bleConnected = false }
            if bleRateLabel != nil { bleRateLabel = nil }
        }
        if !wasReachable && reachable { sendKeepAwakeConfig() }
    }

    private func syncTranslatorConfig() {
        guard isInitialized else { return }
        translator.updateConfig(
            sensitivity: sensitivity, scrollSensitivity: scrollSensitivity,
            invertScroll: invertScroll, modifierMapping: modifierMapping
        )
    }

    private func syncCaptureConfig() {
        guard isInitialized else { return }
        captureEngine.updateToggleShortcut(toggleShortcut)
        updateHUD()
    }

    private func syncGestureConfig() {
        guard isInitialized else { return }
        multitouchMonitor.updateConfig(enabled: gestureConfig.enabled, swipeThreshold: gestureConfig.swipeThreshold)
        if isRemoteActive {
            if gestureConfig.enabled { multitouchMonitor.start() } else { multitouchMonitor.stop() }
        }
    }

    private func updateHUD() {
        if isRemoteActive { hudController.show(shortcut: toggleShortcut, showBorder: showActiveBorderOverlay) }
        else { hudController.hide() }
    }

    private func save(_ key: String, _ value: Any) { if isInitialized { defaults.set(value, forKey: key) } }
    private func saveCodable<T: Encodable>(_ key: String, _ value: T) {
        if isInitialized { defaults.setCodable(value, forKey: key) }
    }
}
