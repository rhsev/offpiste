// Settings: what scrolls the chosen window, shortcuts, the modifiers for choosing it, and the speed.
// Everything is stored in the app's defaults and takes effect at once.
import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - Shortcut

struct Shortcut: Equatable {
    var code: UInt32
    var modifiers: NSEvent.ModifierFlags

    static let usable: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(_ code: Int, _ modifiers: NSEvent.ModifierFlags) {
        self.code = UInt32(code)
        self.modifiers = modifiers.intersection(Self.usable)
    }

    /// Stored as "code:modifiers".
    init?(stored: String) {
        let parts = stored.split(separator: ":").compactMap { UInt($0) }
        guard parts.count == 2, parts[0] < 128 else { return nil }
        self.init(Int(parts[0]), NSEvent.ModifierFlags(rawValue: parts[1]))
    }

    var stored: String { "\(code):\(modifiers.rawValue)" }

    var carbonModifiers: UInt32 {
        var m = 0
        if modifiers.contains(.control) { m |= controlKey }
        if modifiers.contains(.option) { m |= optionKey }
        if modifiers.contains(.shift) { m |= shiftKey }
        if modifiers.contains(.command) { m |= cmdKey }
        return UInt32(m)
    }

    private static let named: [Int: String] = [
        kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_Home: "Home", kVK_End: "End",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_ForwardDelete: "⌦",
        kVK_ANSI_KeypadEnter: "⌤", kVK_Help: "Help",
    ]
    private static let functionKeys: [Int] = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    /// A key alone would be lost for typing, so only function keys may stand without ⌃, ⌥ or ⌘.
    var isAllowed: Bool {
        Self.functionKeys.contains(Int(code)) || !modifiers.isDisjoint(with: [.control, .option, .command])
    }

    /// The character on the key in the current layout.
    var character: String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code),
                           UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars)
        }
        let text = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .controlCharacters)
        return status == noErr && !text.isEmpty ? text : nil
    }

    var text: String {
        let key = Self.named[Int(code)]
            ?? Self.functionKeys.firstIndex(of: Int(code)).map { "F\($0 + 1)" }
            ?? character?.uppercased() ?? "Key \(code)"
        let symbols = modifiers.symbols
        return key.count > 1 && !symbols.isEmpty ? symbols + " " + key : symbols + key
    }
}

extension NSEvent.ModifierFlags {
    var symbols: String {
        (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "")
            + (contains(.shift) ? "⇧" : "") + (contains(.command) ? "⌘" : "")
    }

    var eventFlags: CGEventFlags {
        var f: CGEventFlags = []
        if contains(.control) { f.insert(.maskControl) }
        if contains(.option) { f.insert(.maskAlternate) }
        if contains(.shift) { f.insert(.maskShift) }
        if contains(.command) { f.insert(.maskCommand) }
        return f
    }
}

// MARK: - Settings

final class Settings: ObservableObject {
    enum Action: String, CaseIterable, Identifiable {
        case toggle, up, down
        var id: String { rawValue }
        var number: UInt32 { UInt32(Self.allCases.firstIndex(of: self)!) + 1 }
        var title: String {
            switch self {
            case .toggle: "On or off"
            case .up: "Scroll up"
            case .down: "Scroll down"
            }
        }
        var standard: Shortcut {
            switch self {
            case .toggle: Shortcut(kVK_ANSI_S, [.control, .option])
            case .up: Shortcut(kVK_PageUp, [.control, .option])
            case .down: Shortcut(kVK_PageDown, [.control, .option])
            }
        }
    }

    /// What scrolls the chosen window. The shortcuts always do.
    enum Source: String, CaseIterable, Identifiable {
        case trackpad, wheel
        var id: String { rawValue }
        var title: String { self == .trackpad ? "Trackpad" : "Mouse wheel" }
        var key: String { "source.\(rawValue)" }
    }

    static let standardSources: Set<Source> = [.trackpad]
    static let standardClick: NSEvent.ModifierFlags = Shortcut.usable
    static let standardStep = 180.0
    static let stepRange = 40.0...600.0

    private let defaults: UserDefaults
    /// Called after every change and while a shortcut is being recorded.
    var changed: () -> Void = {}

    @Published private(set) var shortcuts: [Action: Shortcut] = [:]
    @Published private(set) var sources = standardSources
    /// Modifiers that turn a click into choosing a window.
    @Published private(set) var click = standardClick
    /// Points scrolled per key press or knob step.
    @Published private(set) var step = standardStep
    /// Our own shortcuts are released while recording, otherwise they could not be pressed.
    @Published var recording: Action? { didSet { if recording != oldValue { changed() } } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        for action in Action.allCases {
            // An empty string means the shortcut was removed on purpose.
            switch defaults.string(forKey: "shortcut.\(action.rawValue)") {
            case nil: shortcuts[action] = action.standard
            case "": break
            case let stored?: shortcuts[action] = Shortcut(stored: stored) ?? action.standard
            }
        }
        for source in Source.allCases where defaults.object(forKey: source.key) != nil {
            if defaults.bool(forKey: source.key) { sources.insert(source) } else { sources.remove(source) }
        }
        if let raw = defaults.object(forKey: "clickModifiers") as? Int {
            let flags = NSEvent.ModifierFlags(rawValue: UInt(bitPattern: raw)).intersection(Shortcut.usable)
            if Self.isAllowed(click: flags) { click = flags }
        }
        let stored = defaults.double(forKey: "step")
        if stored > 0 { step = min(max(stored, Self.stepRange.lowerBound), Self.stepRange.upperBound) }
    }

    var keysOnly: Bool { sources.isEmpty }

    /// For the menu, in title case.
    var sourceTitle: String {
        if keysOnly { return "Keys" }
        return Source.allCases.filter(sources.contains).map { $0.title.capitalized }.joined(separator: " and ")
    }

    /// Starts a sentence, for example "Trackpad scrolls".
    var sourceScrolls: String {
        if keysOnly { return "Keys scroll" }
        if sources.count > 1 { return "Trackpad and mouse wheel scroll" }
        return sources.first!.title + " scrolls"
    }

    /// One modifier alone already has a meaning in most apps, ⌘-click for example.
    static func isAllowed(click flags: NSEvent.ModifierFlags) -> Bool { flags.symbols.count >= 2 }

    /// Returns why the shortcut was refused, or nil if it was taken.
    func set(_ shortcut: Shortcut?, for action: Action) -> String? {
        if let shortcut {
            if !shortcut.isAllowed { return "Add ⌃, ⌥ or ⌘." }
            if let other = shortcuts.first(where: { $0.key != action && $0.value == shortcut }) {
                return "Already used for “\(other.key.title)”."
            }
        }
        shortcuts[action] = shortcut
        defaults.set(shortcut?.stored ?? "", forKey: "shortcut.\(action.rawValue)")
        changed()
        return nil
    }

    func set(_ source: Source, _ used: Bool) {
        if used { sources.insert(source) } else { sources.remove(source) }
        defaults.set(used, forKey: source.key)
        changed()
    }

    func set(click flags: NSEvent.ModifierFlags) {
        guard Self.isAllowed(click: flags) else { return }
        click = flags
        defaults.set(Int(flags.rawValue), forKey: "clickModifiers")
        changed()
    }

    func set(step value: Double) {
        step = value
        defaults.set(value, forKey: "step")
    }

    func restoreDefaults() {
        let keys = Action.allCases.map { "shortcut.\($0.rawValue)" } + Source.allCases.map(\.key)
        for key in keys + ["clickModifiers", "step"] {
            defaults.removeObject(forKey: key)
        }
        for action in Action.allCases { shortcuts[action] = action.standard }
        sources = Self.standardSources
        click = Self.standardClick
        step = Self.standardStep
        changed()
    }
}

// MARK: - Recorder

/// Shows a shortcut. A click waits for a new one, Escape cancels, Delete removes it.
final class RecorderButton: NSButton {
    var shortcut: Shortcut? { didSet { refresh() } }
    var onRecording: (Bool) -> Void = { _ in }
    var onRecord: (Shortcut?) -> Void = { _ in }
    private(set) var isRecording = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        bezelStyle = .rounded
        target = self
        action = #selector(start)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 150, height: super.intrinsicContentSize.height) }

    private func refresh() { title = isRecording ? "Type shortcut…" : shortcut?.text ?? "None" }

    @objc func start() {
        guard !isRecording else { return stop() }
        window?.makeFirstResponder(self)
        isRecording = true
        refresh()
        onRecording(true)
    }

    private func stop() {
        guard isRecording else { return }
        isRecording = false
        refresh()
        onRecording(false)
    }

    override func resignFirstResponder() -> Bool {
        stop()
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        if !capture(event) { super.keyDown(with: event) }
    }

    // Combinations with ⌘ arrive here and would otherwise go to the menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        capture(event) || super.performKeyEquivalent(with: event)
    }

    private func capture(_ event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return false }
        let pressed = Shortcut(Int(event.keyCode), event.modifierFlags)
        stop()
        if pressed.modifiers.isEmpty && Int(pressed.code) == kVK_Escape { return true }
        let clears = pressed.modifiers.isEmpty && [kVK_Delete, kVK_ForwardDelete].contains(Int(pressed.code))
        onRecord(clears ? nil : pressed)
        return true
    }
}

struct Recorder: NSViewRepresentable {
    @ObservedObject var settings: Settings
    let action: Settings.Action
    @Binding var problem: String?

    func makeNSView(context: Context) -> RecorderButton { RecorderButton() }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.shortcut = settings.shortcuts[action]
        button.setAccessibilityLabel(action.title)
        button.onRecording = { active in
            if active { problem = nil }
            settings.recording = active ? action : settings.recording == action ? nil : settings.recording
        }
        button.onRecord = { problem = settings.set($0, for: action) }
    }
}

// MARK: - Window

struct SourceToggles: View {
    @ObservedObject var settings: Settings

    var body: some View {
        HStack(spacing: 14) {
            ForEach(Settings.Source.allCases) { source in
                Toggle(source.title, isOn: Binding(
                    get: { settings.sources.contains(source) },
                    set: { settings.set(source, $0) }
                ))
                .toggleStyle(.checkbox)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let login: LoginItem
    @State private var problem: String?

    private static let modifiers: [(String, String, NSEvent.ModifierFlags)] = [
        ("⌃", "Control", .control), ("⌥", "Option", .option), ("⇧", "Shift", .shift), ("⌘", "Command", .command),
    ]

    var body: some View {
        Form {
            Section { LoginToggle(login: login) }

            Section {
                LabeledContent("Scroll it with") { SourceToggles(settings: settings) }
            } header: {
                Text("Chosen Window")
            } footer: {
                note("What is not ticked scrolls the window under the pointer as usual. The shortcuts always "
                    + "scroll the chosen window.")
            }

            Section {
                LabeledContent("Click with") {
                    HStack(spacing: 14) {
                        ForEach(Self.modifiers, id: \.0) { symbol, name, flag in
                            Toggle(symbol, isOn: Binding(
                                get: { settings.click.contains(flag) },
                                set: { settings.set(click: $0 ? settings.click.union(flag) : settings.click.subtracting(flag)) }
                            ))
                            .toggleStyle(.checkbox)
                            .accessibilityLabel(name)
                            .disabled(settings.click.contains(flag)
                                && !Settings.isAllowed(click: settings.click.subtracting(flag)))
                        }
                    }
                }
            } header: {
                Text("Choose a Window")
            } footer: {
                note("Hold these keys and click the window that should scroll. A right click with them stops it. "
                    + "At least two are needed.")
            }

            Section {
                ForEach(Settings.Action.allCases) { action in
                    LabeledContent(action.title) {
                        Recorder(settings: settings, action: action, problem: $problem).fixedSize()
                    }
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                note(problem ?? "Click a shortcut and type a new one. Delete removes it, Escape cancels.")
                    .foregroundStyle(problem == nil ? Color.secondary : Color.red)
            }

            Section {
                LabeledContent("Distance per step") {
                    HStack {
                        Slider(value: Binding(get: { settings.step }, set: { settings.set(step: ($0 / 20).rounded() * 20) }),
                               in: Settings.stepRange)
                            .frame(width: 200)
                        Text("\(Int(settings.step)) pt").monospacedDigit().frame(width: 52, alignment: .trailing)
                    }
                }
            } header: {
                Text("Speed")
            } footer: {
                note("For the shortcuts and a keyboard knob. The trackpad and the mouse wheel keep their own.")
            }

            HStack {
                Spacer()
                Button("Restore Defaults") {
                    problem = nil
                    settings.restoreDefaults()
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }
}

final class SettingsWindow {
    private let settings: Settings
    private let login: LoginItem
    private(set) var window: NSWindow?

    init(_ settings: Settings, _ login: LoginItem) {
        self.settings = settings
        self.login = login
    }

    func make() -> NSWindow {
        if let window { return window }
        let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings, login: login)))
        w.title = "offpiste Settings"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        window = w
        return w
    }

    func show() {
        let w = make()
        login.refresh()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
}
