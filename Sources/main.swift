// offpiste: scroll one chosen window with the trackpad, the mouse wheel or two
// keys while the pointer works somewhere else. Menu bar app; `offpiste check` tests delivery.
import AppKit
import ApplicationServices
import Carbon.HIToolbox

// MARK: - Constants

/// While a key is held, this many steps are scrolled per second.
let holdSteps = 11.0
let holdDelay = 0.35
let settings = Settings()

/// Karabiner rules commonly send one of these keys when the hyper key was tapped alone.
/// Karabiner does not see clicks of mice it leaves alone, so a quick hyper click counts as a tap for it.
let hyperTapKeys = [Int64(kVK_F19), Int64(kVK_Escape)]
/// Karabiner's default time limit for a tap, plus some slack.
let hyperTapWindow = 1.2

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

/// The position of the chosen pane in Preview, 0 at the top and 1 at the bottom. A pane
/// with nothing to scroll has no scroll bar. Nil for other apps.
func previewPane(_ w: Window) -> (scrolls: Bool, position: Double)? {
    guard w.app?.bundleIdentifier == "com.apple.Preview", let window = axWindow(w) else { return nil }
    let point = CGPoint(x: w.frame.minX + w.spot.x, y: w.frame.minY + w.spot.y)
    func pane(_ e: AXUIElement, _ depth: Int = 0) -> AXUIElement? {
        if attribute(e, "AXRole") as? String == "AXScrollArea" {
            var frame = CGRect.zero
            guard let value = attribute(e, "AXFrame"),
                  AXValueGetValue(value as! AXValue, .cgRect, &frame) else { return nil }
            return frame.contains(point) ? e : nil
        }
        guard depth < 5 else { return nil }
        for child in attribute(e, "AXChildren") as? [AXUIElement] ?? [] {
            if let hit = pane(child, depth + 1) { return hit }
        }
        return nil
    }
    guard let pane = pane(window) else { return nil }
    guard let bar = attribute(pane, "AXVerticalScrollBar") else { return (false, 0) }
    return (true, attribute(bar as! AXUIElement, "AXValue") as? Double ?? 0.5)
}

/// In Single Page view, Preview turns a page for every single event when the page fits its window.
func turnsPages(_ w: Window) -> Bool { previewPane(w)?.scrolls == false }

// MARK: - Windows

struct Window {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
    /// Where scrolling lands, counted from the top left corner of the window.
    var spot: CGPoint

    var app: NSRunningApplication? { NSRunningApplication(processIdentifier: pid) }
    var appName: String { app?.localizedName ?? "window" }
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
        return Window(id: id, pid: pid, frame: frame, spot: CGPoint(x: frame.width / 2, y: frame.height / 2))
    }
}

/// The focused window of the frontmost app, or its first visible one.
func frontWindow(in windows: [Window] = visibleWindows()) -> Window? {
    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid() else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    if let focused = attribute(app, "AXFocusedWindow") {
        var id: CGWindowID = 0
        if _AXUIElementGetWindow(focused as! AXUIElement, &id) == .success,
           let match = windows.first(where: { $0.id == id }) { return match }
    }
    return windows.first { $0.pid == pid && $0.frame.height > 200 }
}

// MARK: - Delivery

func deliver(_ e: CGEvent, to w: Window) {
    e.location = CGPoint(x: w.frame.minX + w.spot.x, y: w.frame.minY + w.spot.y)
    e.flags = []
    e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(w.id))
    e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(w.id))
    e.setIntegerValueField(windowNumberField, value: Int64(w.id))
    setWindowLocation?(e, w.spot)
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
    /// One event per step instead of an even motion, so that a step turns one page.
    private var pages = false

    func press(_ dir: Double, window: Window) {
        pages = turnsPages(window)
        if pages || pending * dir < 0 { pending = 0 }
        self.window = window
        if pages {
            scroll(window, points: Int32(dir * settings.step))
        } else {
            pending += dir * settings.step
        }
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
        if pages, let window {
            guard let since = heldSince else {
                timer?.invalidate()
                timer = nil
                return
            }
            if Date().timeIntervalSince(since) > holdDelay {
                scroll(window, points: Int32(direction * settings.step))
                heldSince = Date()
            }
            return
        }
        if let since = heldSince, Date().timeIntervalSince(since) > holdDelay {
            pending += direction * settings.step * holdSteps / 120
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

// MARK: - Page swipe

/// In the background, Preview does not turn the page of a PDF at the end of a swipe. A
/// swipe that starts at the edge of a page and leads beyond it is replaced by one event.
final class PageSwipe {
    private enum State { case waiting, passing, turning, done }
    private let window: Window
    private let atTop: Bool, atBottom: Bool
    private var state = State.waiting
    private var x = 0.0, y = 0.0

    /// Nil if the swipe can scroll as usual in both directions.
    init?(_ window: Window) {
        guard let pane = previewPane(window) else { return nil }
        atTop = !pane.scrolls || pane.position < 0.005
        atBottom = !pane.scrolls || pane.position > 0.995
        guard atTop || atBottom else { return nil }
        self.window = window
    }

    /// Returns true if the event must not be delivered.
    func takes(_ event: CGEvent) -> Bool {
        if state == .passing { return false }
        if state == .done { return true }
        x += event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        y += event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        if state == .waiting {
            // The first points show the direction.
            guard abs(x) + abs(y) >= 4 else { return true }
            guard abs(y) >= abs(x), y > 0 ? atTop : atBottom else {
                state = .passing
                // The beginning was held back, so this event becomes the beginning.
                if event.getIntegerValueField(.scrollWheelEventScrollPhase) == 2 {
                    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
                }
                return false
            }
            state = .turning
        }
        if abs(y) >= 30 {
            scroll(window, points: y > 0 ? 40 : -40)
            state = .done
        }
        return true
    }
}

// MARK: - Marker

/// A ring that fades out where a hyper click landed, because the click itself has no visible effect.
final class Marker {
    private var panel: NSPanel?

    func show(at point: CGPoint, on: Bool) {
        panel?.orderOut(nil)
        let size = 44.0
        // Quartz counts from the top of the first screen, AppKit from its bottom.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let p = NSPanel(contentRect: NSRect(x: point.x - size / 2, y: top - point.y - size / 2, width: size, height: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.level = .statusBar
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: CGRect(x: 4, y: 4, width: size - 8, height: size - 8), transform: nil)
        ring.lineWidth = 5
        ring.fillColor = nil
        ring.strokeColor = (on ? NSColor.controlAccentColor : NSColor.systemGray).cgColor
        let view = NSView()
        view.wantsLayer = true
        p.contentView = view
        view.layer?.addSublayer(ring)
        p.orderFrontRegardless()
        panel = p
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.8
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            p.orderOut(nil)
            if self?.panel === p { self?.panel = nil }
        })
    }
}

// MARK: - App

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// Wide enough for every icon, so the menu bar does not shift.
    private let item = NSStatusBar.system.statusItem(withLength: 30)
    private let menu = NSMenu()
    private let keys = KeyScroller()
    private var on = false
    private var chosen: CGWindowID?
    /// The last click, kept so scrolling lands in the pane that was clicked.
    private var click: (window: CGWindowID, offset: CGPoint)?
    private var chosenSpot: CGPoint?
    /// Decided when the fingers touch down and kept until the next touch, so momentum follows.
    private var gestureTarget: Window?
    private var pageSwipe: PageSwipe?
    /// A wheel has no gestures, so its target is looked up again after a short pause.
    private var wheelTarget: Window?
    private var lastWheel = Date.distantPast
    private var tap: CFMachPort?
    private let marker = Marker()
    private let login = LoginItem()
    private lazy var settingsWindow = SettingsWindow(settings, login)
    private lazy var welcomeWindow = WelcomeWindow(settings, login)
    private var hotKeys: [EventHotKeyRef] = []
    private var clickTap: CFMachPort?
    /// The button of a hyper click until it is released.
    private var swallowed: CGMouseButton?
    /// Enabled only for a moment after a hyper click.
    private var hyperTap: CFMachPort?
    private var hyperTapEnd: DispatchWorkItem?
    private var watch: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        menu.delegate = self
        item.menu = menu
        NSApp.mainMenu = mainMenu()
        installHotKeyHandler()
        registerHotKeys()
        settings.changed = { [weak self] in self?.applySettings() }
        updateIcon()
        watchClicks()
        if !AXIsProcessTrusted() { welcomeWindow.show() }
    }

    private func applySettings() {
        registerHotKeys()
        if on { turn(on: true) }
    }

    /// The chosen window if it is visible.
    private func target(in windows: [Window] = visibleWindows()) -> Window? {
        guard var window = windows.first(where: { $0.id == chosen }) else { return nil }
        // After the window shrank the spot may lie outside, then the middle has to do.
        if let spot = chosenSpot, spot.x < window.frame.width, spot.y < window.frame.height {
            window.spot = spot
        }
        return window
    }

    /// The window under a point and the place in it, nil for the place in title bars and toolbars.
    private func hit(_ point: CGPoint) -> (window: Window, offset: CGPoint?)? {
        guard let window = visibleWindows().first(where: { $0.frame.contains(point) }) else { return nil }
        let offset = CGPoint(x: point.x - window.frame.minX, y: point.y - window.frame.minY)
        // Bars at the top do not scroll, a click there says nothing about the pane.
        return (window, offset.y > 90 ? offset : nil)
    }

    private func noteClick(at point: CGPoint) {
        guard let (window, offset) = hit(point), let offset else { return }
        click = (window.id, offset)
        if window.id == chosen { chosenSpot = offset }
    }

    /// Chooses the window under the pointer without bringing it forward.
    private func hyperClick(at point: CGPoint) {
        guard let (window, offset) = hit(point), window.pid != getpid() else { return NSSound.beep() }
        chosen = window.id
        chosenSpot = offset
        turn(on: true)
        if on { marker.show(at: point, on: true) }
    }

    private func hyperRightClick(at point: CGPoint) {
        turn(on: false)
        marker.show(at: point, on: false)
    }

    // MARK: Switching

    /// Off if the redirect is working, otherwise on with the window in front.
    @objc func toggle() {
        guard AXIsProcessTrusted() else { return welcomeWindow.show() }
        if on && target() != nil { return turn(on: false) }
        guard let front = frontWindow() else {
            NSSound.beep()
            return turn(on: false)
        }
        chosen = front.id
        chosenSpot = click?.window == front.id ? click?.offset : nil
        turn(on: true)
    }

    private func turn(on wanted: Bool) {
        on = wanted && (settings.keysOnly ? AXIsProcessTrusted() : startTap())
        if wanted && !on { NSSound.beep() }
        // Off releases the window for the keys, too. They go back to the front window.
        if !on { chosen = nil }
        gestureTarget = nil
        lastWheel = .distantPast
        if let tap { CGEvent.tapEnable(tap: tap, enable: on && !settings.keysOnly) }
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
        let (image, text): (NSImage?, String)
        if !on {
            (image, text) = (Icon.off, "Off, scrolling is normal")
        } else if let window = target() {
            (image, text) = (Icon.on, "\(settings.sourceScrolls) \(window.appName)")
        } else {
            (image, text) = (Icon.missing, "Chosen window not visible, scrolling is normal")
        }
        guard item.button?.toolTip != text else { return }
        item.button?.image = image
        item.button?.setAccessibilityLabel("offpiste, " + text)
        item.button?.toolTip = text
    }

    // MARK: Trackpad and wheel

    private func startTap() -> Bool {
        if tap == nil {
            tap = makeTap([.scrollWheel]) { _, type, event, info in
                let me = Unmanaged<Controller>.fromOpaque(info!).takeUnretainedValue()
                return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            }
        }
        return tap != nil
    }

    private func makeTap(_ types: [CGEventType], _ callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue }, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        return port
    }

    /// Returns true if the event was sent to the chosen window and must not go further.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if on, !settings.keysOnly, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // Only touch surfaces report phases. Wheels and simulated wheel events have none.
        let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        let touch = phase != 0 || momentum != 0
        guard on, settings.sources.contains(touch ? .trackpad : .wheel) else { return false }
        guard touch else { return handleWheel(event) }
        if phase == 1 || phase == 128 {  // fingers begin to move, or rest on the surface
            gestureTarget = target(from: event.location)
            pageSwipe = gestureTarget.flatMap(PageSwipe.init)
        }
        guard let window = gestureTarget, let copy = event.copy() else { return false }
        if let pageSwipe, pageSwipe.takes(copy) { return true }
        deliver(copy, to: window)
        return true
    }

    private func handleWheel(_ event: CGEvent) -> Bool {
        let now = Date()
        if now.timeIntervalSince(lastWheel) > 0.2 { wheelTarget = target(from: event.location) }
        lastWheel = now
        guard let wheelTarget, let copy = event.copy() else { return false }
        deliver(copy, to: wheelTarget)
        return true
    }

    /// The chosen window, unless the pointer is over it. There the normal route reaches the exact spot.
    private func target(from pointer: CGPoint) -> Window? {
        let windows = visibleWindows()
        guard let window = target(in: windows),
              windows.first(where: { $0.frame.contains(pointer) })?.id != window.id else { return nil }
        return window
    }

    // MARK: Hyper click

    private func watchClicks() {
        // Asking for a tap without the permission would bring up the system dialog on its own.
        guard AXIsProcessTrusted() else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.watchClicks() }
            return
        }
        clickTap = makeTap([.leftMouseDown, .leftMouseDragged, .leftMouseUp,
                             .rightMouseDown, .rightMouseDragged, .rightMouseUp]) { _, type, event, info in
            let me = Unmanaged<Controller>.fromOpaque(info!).takeUnretainedValue()
            return me.handleClick(type, event) ? nil : Unmanaged.passUnretained(event)
        }
    }

    /// Returns true for hyper clicks. The window must not see any part of them.
    private func handleClick(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            swallowed = nil
            if let clickTap { CGEvent.tapEnable(tap: clickTap, enable: true) }
            return false
        }
        let button: CGMouseButton = [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(type) ? .left : .right
        switch type {
        case .leftMouseDown, .rightMouseDown:
            let point = event.location
            let hyper = event.flags.intersection(Shortcut.usable.eventFlags) == settings.click.eventFlags
            // The work waits until the event has passed, so clicks are never held up.
            if hyper {
                swallowed = button
                catchHyperTap()
                DispatchQueue.main.async {
                    if button == .left { self.hyperClick(at: point) } else { self.hyperRightClick(at: point) }
                }
            } else {
                if swallowed == button { swallowed = nil }
                if button == .left { DispatchQueue.main.async { self.noteClick(at: point) } }
            }
            return hyper
        case .leftMouseUp, .rightMouseUp:
            guard swallowed == button else { return false }
            swallowed = nil
            return true
        default:
            return swallowed == button
        }
    }

    /// Swallows the key Karabiner sends if the hyper key is released soon after the click.
    private func catchHyperTap() {
        if hyperTap == nil {
            hyperTap = makeTap([.keyDown, .keyUp]) { _, type, event, info in
                guard type == .keyDown || type == .keyUp,
                      hyperTapKeys.contains(event.getIntegerValueField(.keyboardEventKeycode)) else {
                    return Unmanaged.passUnretained(event)
                }
                // One press is enough, the next one was typed.
                if type == .keyUp {
                    let me = Unmanaged<Controller>.fromOpaque(info!).takeUnretainedValue()
                    DispatchQueue.main.async { me.hyperTapEnd?.perform() }
                }
                return nil
            }
        }
        guard let hyperTap else { return }
        CGEvent.tapEnable(tap: hyperTap, enable: true)
        hyperTapEnd?.cancel()
        let end = DispatchWorkItem { CGEvent.tapEnable(tap: hyperTap, enable: false) }
        hyperTapEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + hyperTapWindow, execute: end)
    }

    // MARK: Keys

    private func installHotKeyHandler() {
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
    }

    private func registerHotKeys() {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys = []
        guard settings.recording == nil else { return }
        for (action, shortcut) in settings.shortcuts {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(shortcut.code, shortcut.carbonModifiers,
                                EventHotKeyID(signature: 0x6F66_7069, id: action.number),
                                GetApplicationEventTarget(), 0, &ref)
            if let ref { hotKeys.append(ref) }
        }
    }

    private func hotKey(_ id: UInt32, pressed: Bool) {
        if id == Settings.Action.toggle.number {
            if pressed { toggle() }
            return
        }
        let direction = id == Settings.Action.up.number ? 1.0 : -1.0
        guard pressed else { return keys.release(direction) }
        // While the redirect is off, the keys scroll the front window.
        let windows = visibleWindows()
        guard let window = target(in: windows) ?? frontWindow(in: windows) else { return }
        keys.press(direction, window: window)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateIcon()
        menu.removeAllItems()
        if !AXIsProcessTrusted() {
            add(menu, "Allow Accessibility…", #selector(openWelcome))
            menu.addItem(.separator())
        }
        let window = target()
        if on, window != nil {
            add(menu, "Stop Scrolling with \(settings.sourceTitle)", #selector(toggle), shortcut: settings.shortcuts[.toggle])
        } else {
            let front = frontWindow()
            add(menu, "Scroll \(front?.appName ?? "Front Window") with \(settings.sourceTitle)",
                front == nil ? nil : #selector(toggle), shortcut: settings.shortcuts[.toggle])
        }
        if let window {
            let name = axWindow(window).flatMap { attribute($0, "AXTitle") as? String } ?? ""
            let title = name.isEmpty ? window.appName : name.count > 50 ? name.prefix(49) + "…" : name
            let entry = add(menu, "Window: " + title, nil)
            let icon = window.app?.icon?.copy() as? NSImage
            icon?.size = NSSize(width: 16, height: 16)
            entry.image = icon
        } else {
            add(menu, chosen == nil ? "Window: none chosen" : "Window: not visible", nil)
        }
        menu.addItem(.separator())
        add(menu, "Choose Window: \(settings.click.symbols) Click", nil)
        add(menu, "Stop: \(settings.click.symbols) Right Click", nil)
        let keys = [Settings.Action.up, .down].compactMap { settings.shortcuts[$0]?.text }
        if !keys.isEmpty { add(menu, "Scroll with Keys: " + keys.joined(separator: ", "), nil) }
        menu.addItem(.separator())
        add(menu, "Settings…", #selector(openSettings))
        add(menu, "How to Use offpiste", #selector(openWelcome))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit offpiste", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, shortcut: Shortcut? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        if let shortcut {
            if let character = shortcut.character, shortcut.text.hasSuffix(character.uppercased()) {
                entry.keyEquivalent = character
                entry.keyEquivalentModifierMask = shortcut.modifiers
            } else {
                entry.title += " (\(shortcut.text))"
            }
        }
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    @objc private func openSettings() { settingsWindow.show() }
    @objc private func openWelcome() { welcomeWindow.show() }

    /// Never visible, but it makes ⌘W and ⌘Q work in the settings window.
    private func mainMenu() -> NSMenu {
        let items = NSMenu()
        items.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        items.addItem(withTitle: "Quit offpiste", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let bar = NSMenu()
        bar.addItem(withTitle: "offpiste", action: nil, keyEquivalent: "").submenu = items
        return bar
    }

}

// MARK: - Check

/// Scrolls the front Safari window down and back up, and reads the scroll bar in between.
/// Safari is the reference because it ignores events that are not addressed exactly.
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
    let safari = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first
    guard let window = visibleWindows().first(where: { $0.pid == safari?.processIdentifier && $0.frame.height > 200 }),
          let ax = axWindow(window), let web = webArea(ax),
          let parent = attribute(web, "AXParent"),
          let bar = attribute(parent as! AXUIElement, "AXVerticalScrollBar") else {
        print("No scrollable Safari page is visible.")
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
    print(moved != before ? "OK, Safari scrolls." : "FAILED, Safari ignored the events.")
    return moved != before ? 0 : 1
}

if CommandLine.arguments.dropFirst().first == "check" { exit(check()) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = Controller()
app.delegate = controller
app.run()
