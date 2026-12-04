import AppKit
import SwiftUI

public struct MenuBarPopoverView: View {
    @ObservedObject var appState: AppState
    @Environment(\.openWindow) private var openWindow

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            Divider()
            primaryToggleButton
            if let error = appState.lastErrorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
            if !appState.accessibilityGranted || !appState.inputMonitoringGranted {
                permissionsBanner
            }
            quickControlsSection
            Divider()
            footerSection
        }
        .padding(14)
        .frame(width: 280)
        .onAppear {
            appState.refreshPermissions()
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                Text(appState.activeEndpointLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text(latencyText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                Text(bleStatusText)
                Text("•")
                Text("Keep-Awake \(appState.keepAwakeEnabled ? "ON" : "OFF")")
                    .foregroundStyle(appState.keepAwakeEnabled ? .green : .secondary)
                if appState.keepAwakeArmed {
                    Text("(Armed)")
                        .foregroundStyle(.green)
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            if appState.isRemoteActive && appState.inputRateHz > 0 {
                Text("Capture rate: \(appState.inputRateHz) Hz")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var latencyText: String {
        guard let ms = appState.latencyMs else { return "Offline" }
        return ms == 0 ? "<1 ms" : "\(ms) ms"
    }

    private var bleStatusText: String {
        guard appState.bleConnected else { return "BLE: Disconnected" }
        if let rate = appState.bleRateLabel {
            return "BLE: \(rate)"
        }
        return "BLE: Connected"
    }

    private var primaryToggleButton: some View {
        Button {
            appState.toggleRemoteMode()
        } label: {
            HStack {
                Image(systemName: appState.isRemoteActive ? "laptopcomputer" : "display")
                Text(
                    appState.isRemoteActive
                        ? "Return to Mac (\(appState.toggleShortcut.shortBadge))"
                        : "Switch to ProBook (\(appState.toggleShortcut.shortBadge))"
                )
                .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .tint(appState.isRemoteActive ? .orange : .accentColor)
    }

    private var permissionsBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("Permissions required for input capture.")
                .font(.system(size: 11))
            Spacer()
            Button("Fix") {
                openSettingsWindow()
            }
            .font(.system(size: 11))
        }
        .padding(8)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }

    private var quickControlsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Trackpad Speed")
                    Spacer()
                    Text(String(format: "%.1f×", appState.sensitivity))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.system(size: 12))
                Slider(value: $appState.sensitivity, in: 0.3...3.0, step: 0.1)
            }

            Toggle("Swap Cmd ↔ Ctrl", isOn: $appState.swapCmdCtrl)
                .font(.system(size: 12.5))

            Toggle("Invert Scroll", isOn: $appState.invertScroll)
                .font(.system(size: 12.5))

            Toggle("Keep ProBook Awake", isOn: $appState.keepAwakeEnabled)
                .font(.system(size: 12.5))
        }
    }

    private var footerSection: some View {
        HStack {
            Button("Settings...") {
                openSettingsWindow()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)

            Spacer()

            Button("Quit (⌘Q)") {
                appState.releaseAllOnResignActive()
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .keyboardShortcut("q", modifiers: .command)
        }
        .font(.system(size: 12))
    }

    private var statusDotColor: Color {
        if appState.isRemoteActive { return .green }
        if appState.esp32Reachable { return .blue }
        return .red
    }

    private func openSettingsWindow() {
        openWindow(id: "settings")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
