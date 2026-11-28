import SwiftUI

public struct GesturesSettingsTab: View {
    @ObservedObject var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        Form {
            Section("Trackpad Multi-Finger Gestures") {
                Toggle("Enable 3- & 4-Finger Swipe Gestures", isOn: $appState.gestureConfig.enabled)

                LabeledContent("Swipe Threshold") {
                    HStack {
                        Slider(value: $appState.gestureConfig.swipeThreshold, in: 0.08...0.24, step: 0.01)
                        Text(String(format: "%.0f%%", appState.gestureConfig.swipeThreshold * 100))
                            .frame(width: 40, alignment: .trailing)
                            .monospacedDigit()
                    }
                }
                .disabled(!appState.gestureConfig.enabled)

                Text("Tip: If macOS Spaces/Mission Control triggers locally on the same swipe, set macOS Trackpad Settings to a different finger count (e.g. 4 fingers for Mac, 3 fingers for ProBook).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Gesture Mappings") {
                ForEach(GestureTrigger.allCases) { trigger in
                    GestureBindingRow(
                        trigger: trigger,
                        action: binding(for: trigger),
                        onTest: {
                            let act = appState.gestureConfig.action(for: trigger)
                            appState.translator.sendShortcutMacro(modifiers: act.hidModifiers, usageID: act.usageID)
                        }
                    )
                }
                .disabled(!appState.gestureConfig.enabled)
            }

            Section {
                HStack {
                    Spacer()
                    Button("Reset to Windows Defaults") {
                        appState.gestureConfig.bindings = GestureConfig.defaultBindings()
                    }
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 4)
    }

    private func binding(for trigger: GestureTrigger) -> Binding<GestureShortcutAction> {
        Binding(
            get: { appState.gestureConfig.action(for: trigger) },
            set: { appState.gestureConfig.setAction($0, for: trigger) }
        )
    }
}

private struct GestureBindingRow: View {
    let trigger: GestureTrigger
    @Binding var action: GestureShortcutAction
    let onTest: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(trigger.displayName, isOn: $action.enabled)
                    .fontWeight(.medium)
                Spacer()
                Text(action.summary)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Button("Test", action: onTest)
                    .controlSize(.small)
                    .disabled(!action.enabled)
            }

            if action.enabled {
                HStack(spacing: 10) {
                    modifierToggle("Win", flag: .leftGUI)
                    modifierToggle("Ctrl", flag: .leftCtrl)
                    modifierToggle("Alt", flag: .leftAlt)
                    modifierToggle("Shift", flag: .leftShift)
                    Spacer()
                    Picker("", selection: $action.usageID) {
                        ForEach(GestureKeyOption.commonKeys) { key in
                            Text(key.label).tag(key.usageID)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 145)
                }
                .font(.caption)
            }
        }
        .padding(.vertical, 2)
    }

    private func modifierToggle(_ title: String, flag: HIDModifiers) -> some View {
        Toggle(title, isOn: Binding(
            get: { action.hidModifiers.contains(flag) },
            set: { isOn in
                var mods = action.hidModifiers
                if isOn { mods.insert(flag) } else { mods.remove(flag) }
                action.hidModifiers = mods
            }
        ))
        .toggleStyle(.checkbox)
    }
}
