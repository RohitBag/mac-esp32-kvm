import SwiftUI

public struct InputSettingsTab: View {
    @ObservedObject var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        Form {
            Section("Toggle & Safety Escape Shortcut") {
                Picker("Shortcut", selection: $appState.toggleShortcut) {
                    ForEach(ToggleShortcut.allCases) { shortcut in
                        Text(shortcut.displayName).tag(shortcut)
                    }
                }
                Text("Evaluated before event swallowing so you can always return to macOS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Pointer & Overlay") {
                LabeledContent("Pointer Speed") {
                    HStack {
                        Slider(value: $appState.sensitivity, in: 0.3...3.0, step: 0.1)
                        Text(String(format: "%.1f×", appState.sensitivity))
                            .frame(width: 38, alignment: .trailing)
                            .monospacedDigit()
                    }
                }

                LabeledContent("Scroll Speed") {
                    HStack {
                        Slider(value: $appState.scrollSensitivity, in: 0.3...3.0, step: 0.1)
                        Text(String(format: "%.1f×", appState.scrollSensitivity))
                            .frame(width: 38, alignment: .trailing)
                            .monospacedDigit()
                    }
                }

                Toggle("Invert Scroll Direction", isOn: $appState.invertScroll)
                Toggle("Show 2px Screen Border in Remote Mode", isOn: $appState.showActiveBorderOverlay)
            }

            Section("Modifier Remapping") {
                Picker("Mac Command (⌘) →", selection: $appState.modifierMapping.commandTarget) {
                    ForEach(WindowsModifierTarget.allCases) { target in
                        Text(target.displayName).tag(target)
                    }
                }

                Picker("Mac Control (⌃) →", selection: $appState.modifierMapping.controlTarget) {
                    ForEach(WindowsModifierTarget.allCases) { target in
                        Text(target.displayName).tag(target)
                    }
                }

                Picker("Mac Option (⌥) →", selection: $appState.modifierMapping.optionTarget) {
                    ForEach(WindowsModifierTarget.allCases) { target in
                        Text(target.displayName).tag(target)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
    }
}
