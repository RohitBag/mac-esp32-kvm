import AppKit
import SwiftUI

@MainActor
final class KVMAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSEvent.isMouseCoalescingEnabled = false
        ProcessInfo.processInfo.disableAutomaticTermination("Keep MacKVM menu bar active")

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillResignActive),
            name: NSApplication.willResignActiveNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillTerminate),
            name: NSApplication.willTerminateNotification,
            object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleWillSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @objc private func handleWillResignActive() {
        appState?.releaseAllOnResignActive()
    }

    @objc private func handleWillTerminate() {
        appState?.setRemoteActive(false)
    }

    @objc private func handleWillSleep() {
        appState?.setRemoteActive(false)
    }

    @objc private func handleDidWake() {
        appState?.reconfigureTransport()
        appState?.sendKeepAwakeConfig()
    }
}

@main
struct MacKVMApp: App {
    @NSApplicationDelegateAdaptor(KVMAppDelegate.self) private var appDelegate
    @StateObject private var appState: AppState

    init() {
        let state = AppState()
        _appState = StateObject(wrappedValue: state)
        state.startServices()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(appState: appState)
                .onAppear {
                    appDelegate.appState = appState
                }
        } label: {
            MenuBarIconView(
                isRemoteActive: appState.isRemoteActive,
                esp32Reachable: appState.esp32Reachable
            )
            .onAppear {
                appDelegate.appState = appState
            }
        }
        .menuBarExtraStyle(.window)

        Window("MacKVM Settings", id: "settings") {
            SettingsView(appState: appState)
        }
        .windowResizability(.contentSize)
    }
}

private struct MenuBarIconView: View {
    let isRemoteActive: Bool
    let esp32Reachable: Bool

    var body: some View {
        Image(nsImage: MenuBarCircuitIcon.image(
            isRemoteActive: isRemoteActive,
            esp32Reachable: esp32Reachable
        ))
        .help(isRemoteActive ? "MacKVM: Controlling HP ProBook" : "MacKVM")
    }
}
