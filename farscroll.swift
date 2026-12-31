// farscroll: scroll one chosen window with the trackpad or two keys while the
// mouse works somewhere else. Menu bar app; `farscroll check` tests delivery.
import AppKit
import ApplicationServices
import Carbon.HIToolbox

// MARK: - Settings

let appBundleID = "com.apple.Safari"
let appName = "Safari"
/// Points scrolled per key press or knob step.
/// Change it with `defaults write com.rhsev.farscroll step 240`.
var keyStep: Double {
    let set = UserDefaults.standard.double(forKey: "step")
    return set > 0 ? min(set, 2000) : 180
}
/// Points per second while a key is held.
let holdSpeed = 2000.0
let holdDelay = 0.35

// MARK: - Private calls

// Safari ignores background scrolls that carry no window-relative location.
typealias SetWindowLocation = @convention(c) (CGEvent, CGPoint) -> Void
let setWindowLocation: SetWindowLocation? =
    dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation")
        .map { unsafeBitCast($0, to: SetWindowLocation.self) }
/// Undocumented event field: number of the window the event is meant for.
let windowNumberField = CGEventField(rawValue: 51)!

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

// MARK: - Windows

struct Window {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
}

/// Normal windows on the visible spaces, front to back.
func visibleWindows() -> [Window] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    return list.compactMap { w in
        guard w[kCGWindowLayer as String] as? Int == 0,
              (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let id = w[kCGWindowNumber as String] as? CGWindowID,
              let pid = w[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = w[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return Window(id: id, pid: pid, frame: frame)
    }
}

func appPID() -> pid_t? {
    NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).first?.processIdentifier
}

func frontAppWindow(in windows: [Window] = visibleWindows()) -> Window? {
    guard let pid = appPID() else { return nil }
    return windows.first { $0.pid == pid && $0.frame.height > 200 }
}

// MARK: - Accessibility helpers

func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
}

func axWindow(_ w: Window) -> AXUIElement? {
    let app = AXUIElementCreateApplication(w.pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    return (attribute(app, "AXWindows") as? [AXUIElement])?.first {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow($0, &id) == .success && id == w.id
    }
}

// MARK: - Delivery

func deliver(_ e: CGEvent, to w: Window) {
    e.location = CGPoint(x: w.frame.midX, y: w.frame.midY)
    e.flags = []
    e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(w.id))
    e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(w.id))
    e.setIntegerValueField(windowNumberField, value: Int64(w.id))
    setWindowLocation?(e, CGPoint(x: w.frame.width / 2, y: w.frame.height / 2))
    e.postToPid(w.pid)
}

/// Positive points scroll towards the top of the page.
func scroll(_ w: Window, points: Int32) {
    guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                          wheel1: points, wheel2: 0, wheel3: 0) else { return }
    deliver(e, to: w)
}

// MARK: - Key scrolling

/// Turns key presses into an even motion and keeps going while a key is held.
final class KeyScroller {
    private var pending = 0.0
    private var direction = 0.0
    private var heldSince: Date?
    private var timer: Timer?
    private var window: Window?

    func press(_ dir: Double, window: Window) {
        if pending * dir < 0 { pending = 0 }
        self.window = window
        pending += dir * keyStep
        direction = dir
        heldSince = Date()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func release(_ dir: Double) {
        if dir == direction { heldSince = nil }
    }

    private func tick() {
        if let since = heldSince, Date().timeIntervalSince(since) > holdDelay {
            pending += direction * holdSpeed / 120
        }
        // Send a fifth of the rest per frame, at least one point.
        let part = abs(pending) < 5 ? (pending > 0 ? 1 : -1) * min(abs(pending), 1) : pending / 5
        let whole = part.rounded(.toNearestOrAwayFromZero)
        if whole != 0, let window {
            scroll(window, points: Int32(whole))
            pending -= whole
        }
        if abs(pending) < 0.5 {
            pending = 0
            if heldSince == nil {
                timer?.invalidate()
                timer = nil
            }
        }
    }
}

// MARK: - App

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let keys = KeyScroller()
    private var on = false
    private var chosen: CGWindowID?
    /// Decided when the fingers touch down and kept until the next touch, so momentum follows.
    private var gestureTarget: Window?
    private var tap: CFMachPort?
    private var watch: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        registerHotKeys()
        updateIcon()
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// The chosen window if it is visible.
    private func target(in windows: [Window] = visibleWindows()) -> Window? {
        chosen.flatMap { id in windows.first { $0.id == id } }
    }

    // MARK: Switching

    @objc func toggle() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == appBundleID
            ? frontAppWindow() : nil
        if let front, front.id != chosen {
            chosen = front.id
            turn(on: true)
        } else {
            turn(on: !on)
        }
    }

    @objc func chooseFrontWindow() {
        chosen = frontAppWindow()?.id
        turn(on: chosen != nil)
    }

    private func turn(on wanted: Bool) {
        if wanted && target() == nil { chosen = frontAppWindow()?.id }
        on = wanted && chosen != nil && startTap()
        if wanted && !on { NSSound.beep() }
        gestureTarget = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: on) }
        watch?.invalidate()
        watch = nil
        if on {
            let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.updateIcon() }
            t.tolerance = 1
            RunLoop.main.add(t, forMode: .common)
            watch = t
        }
        updateIcon()
    }

    private func updateIcon() {
        let (symbol, text): (String, String)
        if !on {
            (symbol, text) = ("arrow.up.arrow.down.circle", "Trackpad scrolls normally")
        } else if target() != nil {
            (symbol, text) = ("arrow.up.arrow.down.circle.fill", "Trackpad scrolls \(appName)")
        } else {
            (symbol, text) = ("exclamationmark.circle", "\(appName) window not visible, trackpad scrolls normally")
        }
        guard item.button?.toolTip != text else { return }
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
        item.button?.toolTip = text
    }

    // MARK: Trackpad

    private func startTap() -> Bool {
        if tap != nil { return true }
        let callback: CGEventTapCallBack = { _, type, event, info in
            let me = Unmanaged<Controller>.fromOpaque(info!).takeUnretainedValue()
            return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: 1 << CGEventType.scrollWheel.rawValue, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        tap = port
        return true
    }

    /// Returns true if the event was sent to the chosen window and must not go further.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if on, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // Only touch surfaces report phases. Wheels and simulated wheel events have none.
        let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        guard on, phase != 0 || momentum != 0 else { return false }
        if phase == 1 || phase == 128 {  // fingers begin to move, or rest on the surface
            let windows = visibleWindows()
            let pointer = event.location
            gestureTarget = target(in: windows)
            // Over the chosen window itself the normal route reaches the exact spot.
            if windows.first(where: { $0.frame.contains(pointer) })?.id == gestureTarget?.id {
                gestureTarget = nil
            }
        }
        guard let window = gestureTarget, let copy = event.copy() else { return false }
        deliver(copy, to: window)
        return true
    }

    // MARK: Keys

    private func registerHotKeys() {
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, info in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            Unmanaged<Controller>.fromOpaque(info!).takeUnretainedValue()
                .hotKey(id.id, pressed: GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), nil)
        for (id, code) in [(1, kVK_ANSI_S), (2, kVK_PageUp), (3, kVK_PageDown)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey),
                                EventHotKeyID(signature: 0x6673_636C, id: UInt32(id)),
                                GetApplicationEventTarget(), 0, &ref)
        }
    }

    private func hotKey(_ id: UInt32, pressed: Bool) {
        if id == 1 {
            if pressed { toggle() }
            return
        }
        let direction = id == 2 ? 1.0 : -1.0
        guard pressed else { return keys.release(direction) }
        // The keys work whether or not the trackpad is redirected.
        let windows = visibleWindows()
        guard let window = target(in: windows) ?? frontAppWindow(in: windows) else { return }
        keys.press(direction, window: window)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateIcon()
        menu.removeAllItems()
        if !AXIsProcessTrusted() {
            add(menu, "Allow Accessibility…", #selector(openAccessibilitySettings))
            menu.addItem(.separator())
        }
        let main = add(menu, "Scroll \(appName) with Trackpad", #selector(toggle), key: "s")
        main.state = on ? .on : .off
        var title = "Window: none chosen"
        if chosen != nil {
            title = "Window: not visible"
            if let w = target() {
                let name = axWindow(w).flatMap { attribute($0, "AXTitle") as? String } ?? ""
                title = "Window: " + (name.isEmpty ? "untitled" : name.count > 50 ? name.prefix(49) + "…" : name)
            }
        }
        add(menu, title, nil)
        add(menu, "Use Front \(appName) Window", frontAppWindow() == nil ? nil : #selector(chooseFrontWindow))
        menu.addItem(.separator())
        add(menu, "Scroll with Keys: ⌃⌥ Page Up / Page Down", nil)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit farscroll", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { entry.keyEquivalentModifierMask = [.control, .option] }
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    @objc private func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

// MARK: - Check

/// Scrolls the front window down and back up, and reads the scroll bar in between.
func check() -> Int32 {
    func webArea(_ e: AXUIElement, _ depth: Int = 0) -> AXUIElement? {
        if attribute(e, "AXRole") as? String == "AXWebArea" { return e }
        guard depth < 15 else { return nil }
        for child in attribute(e, "AXChildren") as? [AXUIElement] ?? [] {
            if let hit = webArea(child, depth + 1) { return hit }
        }
        return nil
    }
    guard AXIsProcessTrusted() else { print("Accessibility permission is missing."); return 2 }
    guard setWindowLocation != nil else { print("CGEventSetWindowLocation no longer exists."); return 1 }
    guard let window = frontAppWindow(), let ax = axWindow(window), let web = webArea(ax),
          let parent = attribute(web, "AXParent"),
          let bar = attribute(parent as! AXUIElement, "AXVerticalScrollBar") else {
        print("No scrollable \(appName) page is visible.")
        return 2
    }
    func position() -> Double { attribute(bar as! AXUIElement, "AXValue") as? Double ?? 0 }
    // At the end of the page there is only room upwards.
    let direction: Int32 = position() > 0.5 ? 1 : -1
    func burst(_ d: Int32) {
        for _ in 0..<20 { scroll(window, points: d * 20); usleep(10_000) }
        usleep(500_000)
    }
    let before = position()
    burst(direction)
    let moved = position()
    burst(-direction)
    print(String(format: "scroll bar: %.4f, after scrolling %.4f, back %.4f", before, moved, position()))
    print(moved != before ? "OK, \(appName) scrolls." : "FAILED, \(appName) ignored the events.")
    return moved != before ? 0 : 1
}

if CommandLine.arguments.dropFirst().first == "check" { exit(check()) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = Controller()
app.delegate = controller
app.run()
