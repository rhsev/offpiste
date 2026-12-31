// First start: asks for the Accessibility permission, then shows how to use the
// app. Also the switch for opening at login.
import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Login item

/// macOS keeps this state, and it can change in System Settings, so it is read and never stored.
final class LoginItem: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var problem: String?

    var isOn: Bool { status == .enabled || status == .requiresApproval }

    func refresh() {
        let now = SMAppService.mainApp.status
        if now != status { status = now }
    }

    func set(_ on: Bool) {
        problem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = error.localizedDescription
        }
        refresh()
        // Waiting for approval is reported as an error as well, the view has its own text for it.
        if status == .requiresApproval { problem = nil }
    }
}

struct LoginToggle: View {
    @ObservedObject var login: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Open at login", isOn: Binding(get: { login.isOn }, set: { login.set($0) }))
            if login.status == .requiresApproval {
                HStack {
                    Text("Turned off in System Settings.").foregroundStyle(.secondary)
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                .font(.callout)
            } else if let problem = login.problem {
                Text(problem).font(.callout).foregroundStyle(.red)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
        }
    }
}

// MARK: - Permission

func openAccessibilitySettings() {
    NSWorkspace.shared.open(URL(string:
        "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
}

final class Permission: ObservableObject {
    @Published private(set) var granted: Bool
    private var timer: Timer?

    init(granted: Bool = AXIsProcessTrusted()) { self.granted = granted }

    /// macOS sends no notification for this permission, so it is checked while the window is open.
    func watch() {
        timer?.invalidate()
        granted = AXIsProcessTrusted()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = AXIsProcessTrusted()
            if now != granted { granted = now }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    /// Asks macOS, which adds the app to the list, and opens the list. macOS does not
    /// always show its own dialog, so the button must not depend on it.
    func request() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        openAccessibilitySettings()
    }
}

// MARK: - Window

struct WelcomeView: View {
    @ObservedObject var permission: Permission
    @ObservedObject var settings: Settings
    @ObservedObject var login: LoginItem
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text("offpiste scrolls one window while you work in another.")
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if permission.granted { usage } else { request }
        }
        .padding(24)
        .frame(width: 460)
        .fixedSize()
    }

    private var request: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Allow Accessibility").font(.headline)
            paragraph("macOS asks for this permission before an app may pass scrolling on to other windows. "
                + "Open System Settings and turn on offpiste in the list. If it is missing there, add it "
                + "with the plus button. This window continues by itself.")
            paragraph("With it, offpiste sees mouse clicks and scrolling, and key presses for about a second "
                + "after you choose a window. It saves none of this and sends nothing over the network.")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Open System Settings") { permission.request() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private var usage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How to use it").font(.headline)
            step(1, "Hold \(settings.click.symbols) and click the window that should scroll. A ring marks the spot.")
            step(2, "Work in another window. \(scrolling)")
            step(3, "Hold \(settings.click.symbols) and click the same spot again to stop.")
            if let toggle = settings.shortcuts[.toggle] {
                paragraph("\(toggle.text) or a click on the menu bar icon chooses the window in front. "
                    + "A right click on the icon leads to the settings.")
                    .foregroundStyle(.secondary)
            } else {
                paragraph("A click on the menu bar icon chooses the window in front. "
                    + "A right click on it leads to the settings.")
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Scroll the chosen window with") { SourceToggles(settings: settings) }
                paragraph("Without a mouse, turn both off. The trackpad then works as usual and the keys "
                    + "scroll the chosen window.")
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack(alignment: .top) {
                LoginToggle(login: login)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var scrolling: String {
        let keys = [Settings.Action.up, .down].compactMap { settings.shortcuts[$0]?.text }.joined(separator: " and ")
        if !settings.keysOnly { return "\(settings.sourceScrolls) the chosen one." }
        return keys.isEmpty ? "Set shortcuts for scrolling in the settings." : "\(keys) scroll the chosen one."
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").monospacedDigit().bold().foregroundStyle(.tint)
            paragraph(text)
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).fixedSize(horizontal: false, vertical: true)
    }
}

final class WelcomeWindow: NSObject, NSWindowDelegate {
    private let permission = Permission()
    private let settings: Settings
    private let login: LoginItem
    private var window: NSWindow?

    init(_ settings: Settings, _ login: LoginItem) {
        self.settings = settings
        self.login = login
    }

    func show() {
        if window == nil {
            let view = WelcomeView(permission: permission, settings: settings, login: login,
                                   close: { [weak self] in self?.window?.close() })
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "offpiste"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        permission.watch()
        login.refresh()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { permission.stopWatching() }
}
