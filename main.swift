// Keyboard Lock: blocks the keyboard (and optionally the trackpad) for 1, 3 or 5
// minutes so the laptop can be cleaned. Lives in the menu bar; a global shortcut
// (set in the window) starts a 3-minute lock from anywhere.
//
// Escape hatches while locked: the "Unlock now" button (when the trackpad is
// free), holding Esc for 2 seconds, or the timer running out. If the app ever
// crashes, macOS drops the block with it.

import Cocoa
import Carbon

let bundleID = "com.shubham.keyboardlock"
let shortcutMinutes = 3
let escHoldSeconds = 2.0

// MARK: - Shortcut storage and display

struct Shortcut {
    var keyCode: UInt32
    var mods: NSEvent.ModifierFlags   // only .control .option .shift .command
    var key: String                   // display name of the key, e.g. "L"

    static let fallback = Shortcut(keyCode: 37, mods: [.control, .option, .command], key: "L")

    var display: String {
        var s = ""
        if mods.contains(.control) { s += "⌃" }
        if mods.contains(.option) { s += "⌥" }
        if mods.contains(.shift) { s += "⇧" }
        if mods.contains(.command) { s += "⌘" }
        return s + key
    }

    var carbonMods: UInt32 {
        var m: UInt32 = 0
        if mods.contains(.control) { m |= UInt32(controlKey) }
        if mods.contains(.option) { m |= UInt32(optionKey) }
        if mods.contains(.shift) { m |= UInt32(shiftKey) }
        if mods.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    static func load() -> Shortcut {
        let d = UserDefaults.standard
        guard d.object(forKey: "shortcutKeyCode") != nil, let key = d.string(forKey: "shortcutKey") else { return fallback }
        return Shortcut(keyCode: UInt32(d.integer(forKey: "shortcutKeyCode")),
                        mods: NSEvent.ModifierFlags(rawValue: UInt(d.integer(forKey: "shortcutMods"))),
                        key: key)
    }

    func save() {
        let d = UserDefaults.standard
        d.set(Int(keyCode), forKey: "shortcutKeyCode")
        d.set(Int(mods.rawValue), forKey: "shortcutMods")
        d.set(key, forKey: "shortcutKey")
    }
}

let specialKeys: [UInt16: String] = [
    49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 117: "⌦",
    123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "PgUp", 121: "PgDn",
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
    101: "F9", 109: "F10", 103: "F11", 111: "F12",
]
let functionKeyCodes: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

// MARK: - Global hotkey (Carbon; needs no extra permission)

final class HotKey {
    private var ref: EventHotKeyRef?
    var onPress: () -> Void = {}

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ctx in
            let hk = Unmanaged<HotKey>.fromOpaque(ctx!).takeUnretainedValue()
            DispatchQueue.main.async { hk.onPress() }
            return noErr
        }, 1, &spec, me, nil)
    }

    @discardableResult
    func register(_ s: Shortcut) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x4B424C4B), id: 1)
        return RegisterEventHotKey(s.keyCode, s.carbonMods, id, GetApplicationEventTarget(), 0, &ref) == noErr
    }

    func unregister() {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
    }
}

// MARK: - The blocker (a session event tap that swallows input)

final class Blocker {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var escTimer: Timer?
    var onEscHeld: () -> Void = {}

    static let keyboardTypes: [UInt32] = [
        CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue, CGEventType.flagsChanged.rawValue,
        14, // system-defined: brightness, volume, media keys
    ]
    static let pointerTypes: [UInt32] = [
        1, 2, 3, 4, 5, 6, 7,   // left/right down/up, moved, dragged
        22, 25, 26, 27,        // scroll, other buttons
        18, 19, 20,            // rotate, begin/end gesture
        29, 30, 31, 32, 34,    // gesture, magnify (pinch), swipe, smart zoom, force press
    ]

    var isOn: Bool { tap != nil }

    /// Returns false when macOS has not granted Accessibility permission.
    func start(trackpad: Bool) -> Bool {
        stop()
        var mask: CGEventMask = 0
        for t in Blocker.keyboardTypes { mask |= (1 << CGEventMask(t)) }
        if trackpad { for t in Blocker.pointerTypes { mask |= (1 << CGEventMask(t)) } }

        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: { _, type, event, ctx in
            let b = Unmanaged<Blocker>.fromOpaque(ctx!).takeUnretainedValue()
            return b.handle(type: type, event: event)
        }, userInfo: me) else { return false }

        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    func stop() {
        escTimer?.invalidate(); escTimer = nil
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil; source = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        // Holding Esc for 2 seconds unlocks early (the key itself is still swallowed).
        if type == .keyDown || type == .keyUp {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == 53 {
                if type == .keyDown, escTimer == nil {
                    escTimer = Timer.scheduledTimer(withTimeInterval: escHoldSeconds, repeats: false) { [weak self] _ in
                        self?.escTimer = nil
                        self?.onEscHeld()
                    }
                } else if type == .keyUp {
                    escTimer?.invalidate(); escTimer = nil
                }
            }
        }
        return nil
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var statusItem: NSStatusItem!
    let hotKey = HotKey()
    let blocker = Blocker()
    var shortcut = Shortcut.load()

    // lock state
    var lockEnds: Date?
    var lockedTrackpad = false
    var tick: Timer?

    // window parts
    let idleStack = NSStackView()
    let lockedStack = NSStackView()
    let countdown = NSTextField(labelWithString: "3:00")
    let lockedTitle = NSTextField(labelWithString: "Keyboard locked")
    let lockedHint = NSTextField(labelWithString: "")
    let unlockButton = NSButton(title: "Unlock now", target: nil, action: nil)
    let trackpadBox = NSButton(checkboxWithTitle: "Also lock the trackpad", target: nil, action: nil)
    let shortcutButton = NSButton(title: "", target: nil, action: nil)
    let shortcutNote = NSTextField(labelWithString: "")
    let permissionNote = NSTextField(wrappingLabelWithString: "")
    let permissionButton = NSButton(title: "Open Accessibility settings", target: nil, action: nil)
    var recorder: Any?
    var loginItem: NSMenuItem!

    let launchAgentURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/\(bundleID).plist")

    func applicationDidFinishLaunching(_ note: Notification) {
        // One copy only: if another is running, show its window and leave.
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        let snapshotRun = ProcessInfo.processInfo.environment["KEYBOARD_LOCK_SNAPSHOT"] != nil
        if let other = others.first, !snapshotRun {
            other.activate()
            NSApp.terminate(nil)
            return
        }

        buildWindow()
        buildStatusItem()

        hotKey.onPress = { [weak self] in self?.shortcutPressed() }
        if !hotKey.register(shortcut) {
            shortcutNote.stringValue = "That shortcut is used by another app. Pick a different one."
        }
        blocker.onEscHeld = { [weak self] in self?.unlock() }

        // Start at login: on by default the first time; afterwards keep the saved
        // entry pointing at wherever the app now lives. Only a real .app may do this
        // (snapshot and test runs of the bare binary must not touch it).
        let isInstalledApp = Bundle.main.bundlePath.hasSuffix(".app") &&
            ProcessInfo.processInfo.environment["KEYBOARD_LOCK_SNAPSHOT"] == nil
        if isInstalledApp {
            if !UserDefaults.standard.bool(forKey: "loginChoiceMade") {
                UserDefaults.standard.set(true, forKey: "loginChoiceMade")
                setStartAtLogin(true)
            } else if FileManager.default.fileExists(atPath: launchAgentURL.path) {
                setStartAtLogin(true)
            }
        }
        loginItem.state = FileManager.default.fileExists(atPath: launchAgentURL.path) ? .on : .off

        let env = ProcessInfo.processInfo.environment
        if let shot = env["KEYBOARD_LOCK_SNAPSHOT"] {
            snapshot(to: shot, locked: env["KEYBOARD_LOCK_DEMO"] == "locked")
            return
        }
        if !CommandLine.arguments.contains("--background") { showWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow(); return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) { blocker.stop() }

    // MARK: window

    func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        return l
    }

    func bigButton(_ title: String, minutes: Int) -> NSButton {
        let b = NSButton(title: title, target: self, action: #selector(lockFromButton(_:)))
        b.tag = minutes
        b.bezelStyle = .rounded
        b.controlSize = .large
        b.font = .systemFont(ofSize: 17, weight: .semibold)
        b.widthAnchor.constraint(equalToConstant: 104).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return b
    }

    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 400),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Keyboard Lock"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        // Idle state
        let title = label("Clean your keyboard", size: 22, weight: .bold)
        let sub = label("Pick how long the keyboard should ignore every key.", size: 13, color: .secondaryLabelColor)
        let buttons = NSStackView(views: [bigButton("1 min", minutes: 1), bigButton("3 min", minutes: 3), bigButton("5 min", minutes: 5)])
        buttons.spacing = 12
        let b3 = buttons.arrangedSubviews[1] as! NSButton
        b3.keyEquivalent = "\r"   // 3 min is the default button

        trackpadBox.target = self
        trackpadBox.action = #selector(trackpadToggled)
        trackpadBox.state = UserDefaults.standard.bool(forKey: "lockTrackpad") ? .on : .off
        let trackpadHint = label("Hold Esc for 2 seconds to unlock early.", size: 12, color: .secondaryLabelColor)

        let sep = NSBox(); sep.boxType = .separator
        sep.widthAnchor.constraint(equalToConstant: 360).isActive = true

        let scTitle = label("Shortcut (locks for \(shortcutMinutes) min, works from any app)", size: 13, weight: .medium)
        shortcutButton.target = self
        shortcutButton.action = #selector(recordShortcut)
        shortcutButton.bezelStyle = .rounded
        shortcutButton.controlSize = .large
        shortcutButton.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        shortcutButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
        let scReset = NSButton(title: "Reset", target: self, action: #selector(resetShortcut))
        scReset.bezelStyle = .rounded
        let scRow = NSStackView(views: [shortcutButton, scReset])
        scRow.spacing = 8
        shortcutNote.font = .systemFont(ofSize: 12)
        shortcutNote.textColor = .secondaryLabelColor
        shortcutNote.stringValue = "Click the shortcut to change it."
        refreshShortcutButton()

        permissionNote.font = .systemFont(ofSize: 12)
        permissionNote.textColor = .systemRed
        permissionNote.alignment = .center
        permissionNote.preferredMaxLayoutWidth = 380
        permissionNote.stringValue = "macOS has not allowed Keyboard Lock to block keys yet. Open the settings, switch Keyboard Lock on under Accessibility, then press a lock button again."
        permissionButton.target = self
        permissionButton.action = #selector(openAccessibility)
        permissionButton.bezelStyle = .rounded
        permissionNote.isHidden = true
        permissionButton.isHidden = true

        for v in [title, sub, buttons, trackpadBox, trackpadHint, sep, scTitle, scRow, shortcutNote, permissionNote, permissionButton] {
            idleStack.addArrangedSubview(v)
        }
        idleStack.orientation = .vertical
        idleStack.alignment = .centerX
        idleStack.spacing = 10
        idleStack.setCustomSpacing(4, after: title)
        idleStack.setCustomSpacing(20, after: sub)
        idleStack.setCustomSpacing(18, after: buttons)
        idleStack.setCustomSpacing(2, after: trackpadBox)
        idleStack.setCustomSpacing(16, after: trackpadHint)
        idleStack.setCustomSpacing(16, after: sep)
        idleStack.setCustomSpacing(6, after: scRow)

        // Locked state
        countdown.font = .monospacedDigitSystemFont(ofSize: 72, weight: .bold)
        lockedTitle.font = .systemFont(ofSize: 20, weight: .semibold)
        lockedHint.font = .systemFont(ofSize: 13)
        lockedHint.textColor = .secondaryLabelColor
        lockedHint.alignment = .center
        unlockButton.target = self
        unlockButton.action = #selector(unlockClicked)
        unlockButton.bezelStyle = .rounded
        unlockButton.controlSize = .large
        unlockButton.font = .systemFont(ofSize: 15, weight: .semibold)
        for v in [lockedTitle, countdown, lockedHint, unlockButton] { lockedStack.addArrangedSubview(v) }
        lockedStack.orientation = .vertical
        lockedStack.alignment = .centerX
        lockedStack.spacing = 12
        lockedStack.isHidden = true

        let content = NSView()
        for s in [idleStack, lockedStack] {
            s.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(s)
            NSLayoutConstraint.activate([
                s.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                s.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                s.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 24),
            ])
        }
        window.contentView = content
    }

    func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { stopRecording() }

    // MARK: menu bar

    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Keyboard Lock")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open Keyboard Lock", action: #selector(openFromMenu), keyEquivalent: ""))
        menu.addItem(.separator())
        for m in [1, 3, 5] {
            let item = NSMenuItem(title: "Lock for \(m) minute\(m == 1 ? "" : "s")", action: #selector(lockFromButton(_:)), keyEquivalent: "")
            item.tag = m
            menu.addItem(item)
        }
        menu.addItem(.separator())
        loginItem = NSMenuItem(title: "Start at login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Quit Keyboard Lock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
        statusItem.menu = menu
    }

    @objc func openFromMenu() { showWindow() }

    // MARK: locking

    @objc func lockFromButton(_ sender: Any) {
        let minutes = (sender as? NSButton)?.tag ?? (sender as? NSMenuItem)?.tag ?? shortcutMinutes
        lock(minutes: minutes)
    }

    func shortcutPressed() {
        guard lockEnds == nil, recorder == nil else { return }
        lock(minutes: shortcutMinutes)
    }

    func lock(minutes: Int) {
        guard lockEnds == nil else { return }
        stopRecording()
        let trackpad = trackpadBox.state == .on

        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
            showPermissionProblem()
            return
        }
        guard blocker.start(trackpad: trackpad) else { showPermissionProblem(); return }

        permissionNote.isHidden = true
        permissionButton.isHidden = true
        lockedTrackpad = trackpad
        lockEnds = Date().addingTimeInterval(TimeInterval(minutes * 60))
        showLockedView()
        showWindow()
        NSSound(named: "Tink")?.play()
        tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.updateCountdown() }
        RunLoop.main.add(tick!, forMode: .common)
        updateCountdown()
    }

    func showLockedView() {
        lockedTitle.stringValue = lockedTrackpad ? "Keyboard and trackpad locked" : "Keyboard locked"
        lockedHint.stringValue = lockedTrackpad
            ? "Hold Esc for 2 seconds to unlock early."
            : "Click Unlock now, or hold Esc for 2 seconds, to unlock early."
        unlockButton.isHidden = lockedTrackpad
        idleStack.isHidden = true
        lockedStack.isHidden = false
    }

    func updateCountdown() {
        guard let end = lockEnds else { return }
        let left = max(0, Int(ceil(end.timeIntervalSinceNow)))
        let text = String(format: "%d:%02d", left / 60, left % 60)
        countdown.stringValue = text
        statusItem.button?.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Locked")
        statusItem.button?.title = " " + text
        if left == 0 { unlock() }
    }

    @objc func unlockClicked() { unlock() }

    func unlock() {
        guard lockEnds != nil else { return }
        blocker.stop()
        tick?.invalidate(); tick = nil
        lockEnds = nil
        statusItem.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Keyboard Lock")
        statusItem.button?.title = ""
        lockedStack.isHidden = true
        idleStack.isHidden = false
        NSSound(named: "Glass")?.play()
    }

    func showPermissionProblem() {
        permissionNote.isHidden = false
        permissionButton.isHidden = false
        showWindow()
    }

    @objc func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc func trackpadToggled() {
        UserDefaults.standard.set(trackpadBox.state == .on, forKey: "lockTrackpad")
    }

    // MARK: shortcut recording

    func refreshShortcutButton() { shortcutButton.title = shortcut.display }

    @objc func recordShortcut() {
        if recorder != nil { stopRecording(); return }
        hotKey.unregister()   // so pressing the old combo doesn't start a lock
        shortcutButton.title = "Press keys…"
        shortcutNote.stringValue = "Hold ⌃, ⌥ or ⌘ and press a key. Esc cancels."
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            self?.recorded(e); return nil
        }
    }

    func recorded(_ e: NSEvent) {
        let mods = e.modifierFlags.intersection([.control, .option, .shift, .command])
        if e.keyCode == 53 && mods.isEmpty { stopRecording(); return }
        let isFKey = functionKeyCodes.contains(e.keyCode)
        if mods.intersection([.control, .option, .command]).isEmpty && !isFKey {
            shortcutNote.stringValue = "Include ⌃, ⌥ or ⌘ so normal typing can't set it off."
            return
        }
        let name = specialKeys[e.keyCode] ?? (e.charactersIgnoringModifiers ?? "?").uppercased()
        let candidate = Shortcut(keyCode: UInt32(e.keyCode), mods: mods, key: name)
        if hotKey.register(candidate) {
            shortcut = candidate
            shortcut.save()
            finishRecording(note: "Saved. Press \(shortcut.display) in any app to lock for \(shortcutMinutes) min.")
        } else {
            shortcutNote.stringValue = "\(candidate.display) is used by another app. Try a different one."
        }
    }

    @objc func resetShortcut() {
        stopRecording()
        shortcut = .fallback
        shortcut.save()
        hotKey.register(shortcut)
        refreshShortcutButton()
        shortcutNote.stringValue = "Back to \(shortcut.display)."
    }

    func stopRecording() {
        guard recorder != nil else { return }
        finishRecording(note: "Click the shortcut to change it.")
        hotKey.register(shortcut)
    }

    func finishRecording(note: String) {
        if let r = recorder { NSEvent.removeMonitor(r) }
        recorder = nil
        refreshShortcutButton()
        shortcutNote.stringValue = note
    }

    // MARK: start at login

    @objc func toggleLogin() {
        let on = !FileManager.default.fileExists(atPath: launchAgentURL.path)
        setStartAtLogin(on)
        loginItem.state = on ? .on : .off
    }

    func setStartAtLogin(_ on: Bool) {
        if on {
            let appPath = Bundle.main.bundlePath
            let plist: [String: Any] = [
                "Label": bundleID,
                "ProgramArguments": ["/usr/bin/open", "-g", "-a", appPath, "--args", "--background"],
                "RunAtLoad": true,
            ]
            try? FileManager.default.createDirectory(at: launchAgentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            (plist as NSDictionary).write(to: launchAgentURL, atomically: true)
        } else {
            try? FileManager.default.removeItem(at: launchAgentURL)
        }
    }

    // MARK: picture of the window for checking (no Screen Recording permission needed)

    func snapshot(to path: String, locked: Bool) {
        if locked {
            lockedTrackpad = ProcessInfo.processInfo.environment["KEYBOARD_LOCK_DEMO_TRACKPAD"] == "1"
            countdown.stringValue = "2:47"
            showLockedView()
        }
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            let v = self.window.contentView!
            if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                // Put the see-through capture on a solid background matching light/dark mode.
                let dark = v.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let w = rep.pixelsWide, h = rep.pixelsHigh
                if let img = rep.cgImage,
                   let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                       space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.setFillColor(dark ? CGColor(gray: 0.17, alpha: 1) : CGColor(gray: 0.93, alpha: 1))
                    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
                    if let flat = ctx.makeImage() {
                        let out = NSBitmapImageRep(cgImage: flat)
                        try? out.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    }
                }
            }
            NSApp.terminate(nil)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
