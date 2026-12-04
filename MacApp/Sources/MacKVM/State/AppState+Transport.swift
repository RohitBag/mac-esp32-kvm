import Foundation

extension AppState {
    public var effectiveUseSerial: Bool {
        Self.shouldUseSerialTransport(mode: transportMode, availablePorts: availableSerialPorts)
    }

    nonisolated public static func shouldUseSerialTransport(mode: TransportMode, availablePorts: [String]) -> Bool {
        switch mode {
        case .usbSerial: return true
        case .wifiUDP: return false
        case .auto: return !availablePorts.isEmpty
        }
    }

    public func selectDiscoveredDevice(_ device: DiscoveredDevice) {
        useManualHost = true
        manualHost = device.host
        port = Int(device.port)
    }

    public func handleTransportModeChange(from oldMode: TransportMode, to newMode: TransportMode) {
        let wasSerial = Self.shouldUseSerialTransport(mode: oldMode, availablePorts: availableSerialPorts)
        let wantSerial = Self.shouldUseSerialTransport(mode: newMode, availablePorts: availableSerialPorts)
        if wasSerial != wantSerial {
            syncESP32ModeAndReconnect(toSerial: wantSerial)
        } else {
            reconfigureTransport()
        }
    }

    public func handleSerialPortsChanged(_ ports: [String]) {
        availableSerialPorts = ports
        if let first = ports.first, !ports.contains(serialPortPath) {
            serialPortPath = first
        }
        guard transportMode == .auto else {
            if transportMode == .usbSerial && !ports.isEmpty && !serialTransport.isOpen {
                reconfigureTransport()
            }
            return
        }

        let wantSerial = !ports.isEmpty
        if wantSerial && !activeTransportIsSerial {
            // Immediate zero-Wi-Fi handoff when USB-C is plugged in.
            if esp32Reachable && networkTransport.isStarted {
                networkTransport.send(KVMPacket.setTransportMode(serialEnabled: true))
            }
            networkTransport.stop()
            reconfigureTransport()
        } else if !wantSerial && activeTransportIsSerial {
            serialTransport.close()
            reconfigureTransport()
        } else if wantSerial && !serialTransport.isOpen {
            reconfigureTransport()
        }
    }

    public func syncESP32ModeAndReconnect(toSerial: Bool) {
        let packet = KVMPacket.setTransportMode(serialEnabled: toSerial)
        let portPath = resolvedSerialPortPath()
        if toSerial {
            if esp32Reachable && networkTransport.isStarted {
                networkTransport.send(packet)
                networkTransport.stop()
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    self?.reconfigureTransport()
                }
            } else {
                serialTransport.close()
                networkTransport.stop()
                Task.detached {
                    _ = WifiProvisioner.sendModeCommand(portPath: portPath, serialEnabled: true)
                    await MainActor.run { [weak self] in self?.reconfigureTransport() }
                }
            }
        } else {
            if serialTransport.isOpen {
                serialTransport.sendSync(packet)
                serialTransport.close()
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    self?.reconfigureTransport()
                }
            } else {
                reconfigureTransport()
            }
        }
    }

    public func reconfigureTransport() {
        guard isInitialized else { return }
        let useSerial = effectiveUseSerial
        activeTransportIsSerial = useSerial

        if useSerial {
            let targetPort = resolvedSerialPortPath()
            networkTransport.stop()
            if !serialTransport.isOpen {
                esp32Reachable = false
                latencyMs = nil
            }
            serialTransport.configure(portPath: targetPort)
            translator.packetSender = { [serialTransport] data in serialTransport.send(data) }
            activeEndpointLabel = "USB-C Direct • Wi-Fi OFF"
            return
        }

        serialTransport.close()
        translator.packetSender = { [networkTransport] data in networkTransport.send(data) }
        let targetPort = UInt16(clamping: max(1, min(65535, port)))
        if useManualHost || discoveredDevices.isEmpty {
            let host = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedHost = host.isEmpty ? "esp32-kvm.local" : host
            activeEndpointLabel = "\(resolvedHost):\(targetPort)"
            networkTransport.connect(host: resolvedHost, port: targetPort)
        } else if let first = discoveredDevices.first {
            activeEndpointLabel = "\(first.host):\(first.port)"
            networkTransport.connect(host: first.host, port: first.port)
        }
    }

    private func resolvedSerialPortPath() -> String {
        if availableSerialPorts.contains(serialPortPath) {
            return serialPortPath
        }
        return availableSerialPorts.first ?? serialPortPath
    }
}
