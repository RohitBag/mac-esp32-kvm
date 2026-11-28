import AppKit
import SwiftUI

public struct PermissionsSettingsTab: View {
    @ObservedObject var appState: AppState
    private let pollTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        Form {
            Section("Required macOS Privacy Permissions") {
                permissionRow(
                    title: "Accessibility",
                    subtitle: "Required for global CGEventTap interception and cursor detachment.",
                    granted: appState.accessibilityGranted,
                    onRequest: {
                        PermissionsManager.promptAccessibility()
                        PermissionsManager.openAccessibilitySettings()
                    }
                )

                permissionRow(
                    title: "Input Monitoring",
                    subtitle: "Required to read raw keyboard and trackpad events.",
                    granted: appState.inputMonitoringGranted,
                    onRequest: {
                        PermissionsManager.requestInputMonitoring()
                        PermissionsManager.openInputMonitoringSettings()
                    }
                )
            }

            Section("Troubleshooting") {
                Text("If you moved MacKVM.app (e.g. to /Applications) or rebuilt it, remove old MacKVM entries with \"−\" in System Settings, add the running copy with \"+\", toggle it ON, then click Relaunch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Button("Refresh Status") {
                        appState.refreshPermissions()
                    }
                    Spacer()
                    Button("Relaunch MacKVM") {
                        relaunchApp()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
        .onAppear {
            appState.refreshPermissions()
        }
        .onReceive(pollTimer) { _ in
            appState.refreshPermissions()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.refreshPermissions()
        }
    }

    private func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    private func permissionRow(
        title: String,
        subtitle: String,
        granted: Bool,
        onRequest: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).fontWeight(.semibold)
                    Text(granted ? "Granted" : "Required")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (granted ? Color.green : Color.orange).opacity(0.18),
                            in: Capsule()
                        )
                        .foregroundStyle(granted ? .green : .orange)
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(granted ? "Open Settings" : "Grant Access", action: onRequest)
        }
    }
}
