import Foundation

extension AppState {
    public func selectDiscoveredDevice(_ device: DiscoveredDevice) {
        useManualHost = true
        manualHost = device.host
        port = Int(device.port)
    }

    public func syncESP32ModeAndReconnect(toSerial: Bool) {
        let packet = KVMPacket.setTransportMode(serialEnabled: toSerial)
        let portPath = serialPortPath
        if toSerial {
            if esp32Reachable && networkTransport.isStarted {
                networkTransport.send(packet)
                networkTransport.stop()
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 500_000_000)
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
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    self?.reconfigureTransport()
                }
            } else {
                reconfigureTransport()
            }
        }
    }

    public func reconfigureTransport() {
        guard isInitialized else { return }
        if transportMode == .usbSerial {
            networkTransport.stop()
            esp32Reachable = false
            latencyMs = nil
            serialTransport.configure(portPath: serialPortPath)
            translator.packetSender = { [serialTransport] data in serialTransport.send(data) }
            activeEndpointLabel = serialPortPath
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
}
