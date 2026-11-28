import SwiftUI

public struct WifiProvisionSection: View {
    @Binding var serialPorts: [String]
    @State private var selectedPort: String = USBSerialTransport.availableSerialPorts().first ?? "/dev/cu.usbserial-110"
    @State private var ssid: String = ""
    @State private var password: String = ""
    @State private var isSaving = false
    @State private var statusText: String?
    @State private var isError = false

    public init(serialPorts: Binding<[String]>) {
        self._serialPorts = serialPorts
    }

    public var body: some View {
        Section("Update ESP32 Wi-Fi (via USB)") {
            HStack {
                Picker("ESP32 USB Port", selection: $selectedPort) {
                    if !serialPorts.contains(selectedPort) {
                        Text(selectedPort).tag(selectedPort)
                    }
                    ForEach(serialPorts, id: \.self) { port in
                        Text(port).tag(port)
                    }
                }
                Button("Refresh") {
                    serialPorts = USBSerialTransport.availableSerialPorts()
                    if let first = serialPorts.first {
                        selectedPort = first
                    }
                }
            }

            TextField("New Wi-Fi SSID (2.4 GHz)", text: $ssid)
                .textFieldStyle(.roundedBorder)

            SecureField("New Wi-Fi Password", text: $password)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button(isSaving ? "Saving..." : "Save Wi-Fi to ESP32") {
                    saveWifi()
                }
                .disabled(isSaving || ssid.trimmingCharacters(in: .whitespaces).isEmpty)

                if isSaving {
                    ProgressView().controlSize(.small)
                }
            }

            if let statusText {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(isError ? .red : .green)
            }
        }
    }

    private func saveWifi() {
        isSaving = true
        statusText = "Connecting to ESP32 over USB..."
        isError = false

        Task {
            let result = await WifiProvisioner.provisionESP32(
                portPath: selectedPort,
                ssid: ssid,
                password: password
            )
            await MainActor.run {
                isSaving = false
                switch result {
                case .success(let message):
                    isError = false
                    statusText = message
                case .failure(let error):
                    isError = true
                    statusText = error.localizedDescription
                }
            }
        }
    }
}
