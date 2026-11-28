import AppKit
import SwiftUI

private final class CaptureFocusWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
public final class ActiveHUDController {
    private var pillPanel: NSPanel?
    private var borderPanel: NSPanel?
    private var focusWindow: CaptureFocusWindow?
    private var previousApp: NSRunningApplication?
    private var isShowing = false
    private var cursorHidden = false

    public init() {}

    public func show(shortcut: ToggleShortcut, showBorder: Bool) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        if !isShowing {
            isShowing = true
            let front = NSWorkspace.shared.frontmostApplication
            if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
                previousApp = front
            }
            activateCaptureFocus(on: screen)
            if !cursorHidden {
                NSCursor.hide()
                cursorHidden = true
            }
        }
        showPill(on: screen, shortcut: shortcut)
        if showBorder {
            showBorderOverlay(on: screen)
        } else {
            borderPanel?.orderOut(nil)
        }
    }

    public func hide() {
        pillPanel?.orderOut(nil)
        borderPanel?.orderOut(nil)
        focusWindow?.orderOut(nil)
        if cursorHidden {
            NSCursor.unhide()
            cursorHidden = false
        }
        if isShowing {
            isShowing = false
            let appToRestore = previousApp
            previousApp = nil
            appToRestore?.activate(options: [])
        }
    }

    private func activateCaptureFocus(on screen: NSScreen) {
        let rect = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 1, height: 1)
        let win = focusWindow ?? CaptureFocusWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.level = .floating
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        win.setFrame(rect, display: false)
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        focusWindow = win
    }

    private func showPill(on screen: NSScreen, shortcut: ToggleShortcut) {
        let width: CGFloat = 390
        let height: CGFloat = 36
        let visible = screen.visibleFrame
        let frame = NSRect(
            x: visible.midX - (width / 2),
            y: visible.maxY - height - 10,
            width: width,
            height: height
        )
        let panel = pillPanel ?? makeOverlayPanel(frame: frame)
        panel.setFrame(frame, display: true)
        panel.contentView = NSHostingView(rootView: HUDPillView(hint: shortcut.hudReturnHint))
        panel.orderFrontRegardless()
        pillPanel = panel
    }

    private func showBorderOverlay(on screen: NSScreen) {
        let panel = borderPanel ?? makeOverlayPanel(frame: screen.frame)
        panel.setFrame(screen.frame, display: true)
        panel.contentView = NSHostingView(rootView: ScreenBorderOverlayView())
        panel.orderFrontRegardless()
        borderPanel = panel
    }

    private func makeOverlayPanel(frame: NSRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }
}

private struct HUDPillView: View {
    let hint: String

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Color.green).frame(width: 9, height: 9)
            Text("Controlling HP ProBook").font(.system(size: 12.5, weight: .semibold))
            Text("•").foregroundStyle(.secondary)
            Text(hint).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.green.opacity(0.65), lineWidth: 1))
    }
}

private struct ScreenBorderOverlayView: View {
    var body: some View {
        Rectangle().strokeBorder(Color.green.opacity(0.75), lineWidth: 2).ignoresSafeArea()
    }
}
