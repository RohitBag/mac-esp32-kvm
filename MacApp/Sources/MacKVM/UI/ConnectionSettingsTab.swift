import SwiftUI

public struct ConnectionSettingsTab: View {
    @ObservedObject var appState: AppState
    @State private var serialPorts: [String] = USBSerialTransport.availableSerialPorts()

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        Form {
            Section("Transport Mode") {
                Picker("Transport", selection: $appState.transportMode) {
                    ForEach(TransportMode.allCases) { mode in
                        Text(mode.shortLabel).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text(
                        appState.activeTransportIsSerial
                            ? "Active: USB-C Direct • Wi-Fi OFF (460800 baud)"
                            : "Active: Wi-Fi UDP (Port \(appState.port))"
                    )
                    .font(.caption)
                    .foregroundStyle(appState.activeTransportIsSerial ? .green : .secondary)
                    Spacer()
                    if let rate = appState.bleRateLabel, appState.bleConnected {
                        Text("BLE: \(rate)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Button("Re-Sync ESP32 Mode") {
                        appState.syncESP32ModeAndReconnect(toSerial: appState.effectiveUseSerial)
                    }
                    Spacer()
                    if appState.transportMode == .auto {
                        Text(
                            appState.availableSerialPorts.isEmpty
                                ? "No USB-C ESP32 detected — using Wi-Fi fallback"
                                : "USB-C detected — Wi-Fi disabled"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }

            if appState.transportMode != .wifiUDP {
                serialSection
            }
            if appState.transportMode != .usbSerial {
                wifiSection
                if appState.transportMode == .wifiUDP {
                    WifiProvisionSection(serialPorts: $serialPorts)
                }
            }

            Section("Autonomous Keep-Awake") {
                Toggle(isOn: $appState.keepAwakeEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep my other PC awake")
                        Text("Runs autonomously on ESP32 even when this Mac is asleep")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Picker("Interval Preset", selection: $appState.keepAwakePreset) {
                    ForEach(KeepAwakePreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .disabled(!appState.keepAwakeEnabled)
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
        .onChange(of: appState.availableSerialPorts) { newPorts in
            serialPorts = newPorts
        }
    }

    private var wifiSection: some View {
        Section("ESP32 Wi-Fi Endpoint") {
            if appState.discoveredDevices.isEmpty {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Scanning mDNS (_esp32kvm._udp.local)...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(appState.discoveredDevices) { device in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(device.name)
                            Text("\(device.host):\(device.port)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Use") {
                            appState.selectDiscoveredDevice(device)
                        }
                    }
                }
            }

            Toggle("Use manual host / IP override", isOn: $appState.useManualHost)

            HStack {
                TextField("Host or IP", text: $appState.manualHost)
                    .textFieldStyle(.roundedBorder)
                TextField("Port", value: $appState.port, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 76)
            }
        }
    }

    private var serialSection: some View {
        Section("USB-Serial Bridge (Zero Radio Contention)") {
            HStack {
                Picker("Serial Device", selection: $appState.serialPortPath) {
                    if !serialPorts.contains(appState.serialPortPath) {
                        Text(appState.serialPortPath).tag(appState.serialPortPath)
                    }
                    ForEach(serialPorts, id: \.self) { port in
                        Text(port).tag(port)
                    }
                }
                Button("Refresh") {
                    let ports = USBSerialTransport.availableSerialPorts()
                    serialPorts = ports
                    appState.handleSerialPortsChanged(ports)
                }
            }
            Text("Note: Keep-Awake while MacBook lid is closed requires external USB wall power.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
