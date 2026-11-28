import SwiftUI

public struct SettingsView: View {
    @ObservedObject var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        TabView {
            ConnectionSettingsTab(appState: appState)
                .tabItem {
                    Label("Connection", systemImage: "wifi")
                }

            InputSettingsTab(appState: appState)
                .tabItem {
                    Label("Input", systemImage: "keyboard")
                }

            GesturesSettingsTab(appState: appState)
                .tabItem {
                    Label("Gestures", systemImage: "hand.draw")
                }

            PermissionsSettingsTab(appState: appState)
                .tabItem {
                    Label("Permissions", systemImage: "lock.shield")
                }
        }
        .frame(width: 580, height: 480)
        .padding(10)
    }
}
