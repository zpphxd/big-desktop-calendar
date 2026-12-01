import AppKit
import Carbon.HIToolbox
import Combine
import CoreImage
import Observation
import ServiceManagement
import Sparkle
import SwiftUI

@main
struct BigCalendarMain {
    @MainActor static func main() {
        LegacySettings.bringOver()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // no Dock icon; lives in the menu bar
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// Settings saved by earlier builds, under the app's old identifier, come along once.
enum LegacySettings {
    static func bringOver() {
        let d = UserDefaults.standard
        guard let id = Bundle.main.bundleIdentifier, id != "local.bigcalendar",
              ProcessInfo.processInfo.environment["BIGCAL_DATA_DIR"] == nil,
              !d.bool(forKey: "broughtOverLegacySettings") else { return }
        d.set(true, forKey: "broughtOverLegacySettings")
        guard let old = d.persistentDomain(forName: "local.bigcalendar") else { return }
        for (key, value) in old where d.object(forKey: key) == nil { d.set(value, forKey: key) }
    }
}

/// Borderless window that can still take keyboard input (for typing into days).
final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Per-window link between the app and that screen's calendar: the space to leave for the menu bar
/// and Dock (kept live), and the right-click handler the calendar installs.
@MainActor
final class WindowBridge: ObservableObject {
    @Published var insets: EdgeInsets
    @Published var wallpaper: CGImage?
    @Published var tint: WallpaperTint?
    var overlayOpen = false   // a card, the drawer, or the sticker kit is open on this screen
    var wallpaperURL: URL?
    var rightClick: ((NSEvent) -> Bool)?
    let shiftHover = ShiftHover()
    var gridFrame: CGRect = .zero   // where this screen's year grid is (window coordinates, top-left origin)
    init(insets: EdgeInsets) { self.insets = insets }

    static func insets(for screen: NSScreen) -> EdgeInsets {
        let f = screen.frame, v = screen.visibleFrame
        return EdgeInsets(top: f.maxY - v.maxY, leading: v.minX - f.minX, bottom: v.minY - f.minY, trailing: f.maxX - v.maxX)
    }
}

/// Where the pointer is on one screen's calendar while Shift is held (window coordinates, top-left origin),
/// or nil. Kept apart from the bridge so only the hover bubble redraws as the pointer moves.
@Observable @MainActor
final class ShiftHover {
    var point: CGPoint?
}

/// Lets the first click on an inactive window press the button under it.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = CalendarStore()
    private var windows: [NSWindow] = []
    private var bridges: [ObjectIdentifier: (bridge: WindowBridge, screen: NSScreen)] = [:]
    private var dockTimer: Timer?
    private var pills: [NSWindow] = []
    private var statusItem: NSStatusItem!
    private var showingDesktop = false
    private var peeking = false
    private let launchedAt = Date()
    private var lastPeekToggle = Date.distantPast
    private var hotKeyRegistered = false
    private var hotKeyRef: EventHotKeyRef?
    private var cancellables = Set<AnyCancellable>()
    private let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    /// Sparkle: checks the website's update feed once a day and installs new versions (see Info.plist).
    private var updater: SPUStandardUpdaterController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        // Back after "Remove from Desktop": it opens at login again if it did before.
        if UserDefaults.standard.bool(forKey: "reEnableLoginOnReturn") {
            UserDefaults.standard.removeObject(forKey: "reEnableLoginOnReturn")
            try? SMAppService.mainApp.register()
        }
        buildMainMenu()
        buildStatusItem()
        buildWindows()
        registerHotKey()

        // Cross-fade instead of snapping when the look changes.
        store.$theme.dropFirst().sink { [weak self] t in
            self?.crossfade()
            self?.applyAppearance(t)
        }.store(in: &cancellables)
        store.$alignWeekdays.dropFirst().sink { [weak self] _ in self?.crossfade() }.store(in: &cancellables)

        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.buildWindows() }
        }
        nc.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store.dayChanged() }
        }
        // Follow the Mac's light/dark mode when that's turned on in Settings.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
                                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store.applySystemAppearance() }
        }
        store.applySystemAppearance()
        nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.endPeek() }
        }
        nc.addObserver(forName: .bigCalendarOpenSettings, object: nil, queue: .main) { [weak self] note in
            let tab = (note.object as? String).flatMap(SettingsTab.init(rawValue:)) ?? .general
            Task { @MainActor in self?.openSettings(tab) }
        }
        nc.addObserver(forName: .bigCalendarRemove, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.removeFromDesktop() }
        }
        nc.addObserver(forName: .bigCalendarCheckForUpdates, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.checkForUpdates() }
        }
        nc.addObserver(forName: .bigCalendarShowDesktop, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.setShowingDesktop(true) }
        }
        // Esc: close whatever is open; with nothing open, end a peek.
        // Right-click / two-finger click / control-click anywhere on a calendar: its menu.
        NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            guard let self, let window = event.window, let entry = self.bridges[ObjectIdentifier(window)] else { return event }
            if event.type == .leftMouseDown && !event.modifierFlags.contains(.control) { return event }
            return entry.bridge.rightClick?(event) == true ? nil : event
        }
        // Keep the calendar just above the Dock when it's always shown, full height when it hides.
        dockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshInsets() }
        }
        // Hold Shift over a day to see what's on it. Polled, because the calendar is rarely the active app
        // and key events don't reach it then; reading the Shift key and pointer needs no permissions.
        shiftTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollShift() }
        }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // ⌃⌥C while the calendar is the active app (the system shortcut doesn't always arrive then).
            if event.keyCode == UInt16(kVK_ANSI_C),
               event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == [.control, .option] {
                self.togglePeek()
                return nil
            }
            guard event.keyCode == 53, let window = event.window as? DesktopWindow else { return event }
            window.makeFirstResponder(nil)
            let bridge = self.bridges[ObjectIdentifier(window)]?.bridge
            if bridge?.overlayOpen != true && !self.store.searchActive && self.peeking {
                self.endPeek()
            } else {
                NotificationCenter.default.post(name: .bigCalendarEscape, object: bridge)   // just this screen
            }
            return nil
        }
    }

    // MARK: Shift-hover

    private var shiftTimer: Timer?
    private var shiftSince: Date?

    /// Shows the day bubble on the screen whose calendar is under the pointer, once Shift has been held
    /// on its own for a moment (so typing a capital letter doesn't flash it).
    private func pollShift() {
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .function, .numericPad])
        let typingHere = NSApp.isActive && NSApp.keyWindow?.firstResponder is NSText
        if flags == .shift && !typingHere && !showingDesktop && store.editingStickyID == nil {
            if shiftSince == nil { shiftSince = Date() }
        } else {
            shiftSince = nil
        }
        let held = shiftSince.map { Date().timeIntervalSince($0) >= 0.18 } ?? false
        let mouse = NSEvent.mouseLocation
        // The calendar has to be what's actually under the pointer, not hidden behind another window.
        let top = held ? NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0) : -1
        for window in windows {
            guard let bridge = bridges[ObjectIdentifier(window)]?.bridge else { continue }
            var point: CGPoint?
            if held, window.windowNumber == top, !bridge.overlayOpen, let view = window.contentView {
                let p = window.convertPoint(fromScreen: mouse)
                point = CGPoint(x: p.x, y: view.bounds.height - p.y)
            }
            if bridge.shiftHover.point != point { bridge.shiftHover.point = point }
        }
    }

    // MARK: Windows

    private func buildWindows() {
        (windows + pills).forEach { $0.orderOut(nil) }
        windows = []
        pills = []
        bridges = [:]
        for screen in NSScreen.screens {
            windows.append(makeCalendarWindow(for: screen))
            pills.append(makePill(for: screen))
        }
        applyAppearance(store.theme)
        refreshVisibility()
    }

    private func makeCalendarWindow(for screen: NSScreen) -> NSWindow {
        let window = DesktopWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: false)
        // One step above the desktop icons, far below every normal app window.
        window.level = desktopLevel
        // fullScreenAuxiliary: also present in full-screen app spaces (hidden behind the app until you peek).
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.isReleasedWhenClosed = false

        let bridge = WindowBridge(insets: WindowBridge.insets(for: screen))
        bridges[ObjectIdentifier(window)] = (bridge, screen)
        loadWallpaper(into: bridge, for: screen)
        window.contentView = FirstClickHostingView(rootView: CalendarRootView(store: store, bridge: bridge))
        return window
    }

    private func loadWallpaper(into bridge: WindowBridge, for screen: NSScreen) {
        bridge.wallpaperURL = NSWorkspace.shared.desktopImageURL(for: screen)
        let (image, tint) = wallpaper(for: screen)
        bridge.wallpaper = image
        bridge.tint = tint
    }

    private var tick = 0

    private func refreshInsets() {
        tick += 1
        // Every few seconds: a new wallpaper refreshes the glass and tinted looks.
        if tick % 4 == 0 {
            for (_, entry) in bridges where NSWorkspace.shared.desktopImageURL(for: entry.screen) != entry.bridge.wallpaperURL {
                loadWallpaper(into: entry.bridge, for: entry.screen)
            }
        }
        for (_, entry) in bridges {
            let now = WindowBridge.insets(for: entry.screen)
            if now != entry.bridge.insets {
                withAnimation(.easeInOut(duration: 0.25)) { entry.bridge.insets = now }
            }
        }
    }

    private func makePill(for screen: NSScreen) -> NSWindow {
        let size = NSSize(width: 160, height: 56)
        let v = screen.visibleFrame
        let pill = DesktopWindow(contentRect: NSRect(x: v.maxX - size.width - 20, y: v.minY + 16, width: size.width, height: size.height),
                                 styleMask: [.borderless], backing: .buffered, defer: false)
        pill.level = desktopLevel
        pill.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        pill.isOpaque = false
        pill.backgroundColor = .clear
        pill.hasShadow = false
        pill.isReleasedWhenClosed = false
        pill.contentView = FirstClickHostingView(rootView: ReturnPill { [weak self] in self?.setShowingDesktop(false) })
        return pill
    }

    private func crossfade() {
        for w in windows {
            guard let view = w.contentView else { continue }
            view.wantsLayer = true
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.3
            view.layer?.add(fade, forKey: "themeFade")
        }
    }

    // MARK: Settings window

    private var settingsWindow: NSWindow?

    func openSettings(_ tab: SettingsTab = .general) {
        endPeek()
        let window = settingsWindow ?? {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: settingsSize),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Big Desktop Calendar Settings"
            w.isReleasedWhenClosed = false
            settingsWindow = w
            return w
        }()
        window.contentView = NSHostingView(rootView: SettingsView(store: store, tab: tab))
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func openSettingsFromMenu() { openSettings(.general) }

    private func applyAppearance(_ theme: ThemeID) {
        windows.forEach { $0.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua) }
    }

    private func refreshVisibility() {
        let showCalendar = peeking || !showingDesktop
        for w in windows {
            w.level = peeking ? .floating : desktopLevel
            if showCalendar { w.orderFrontRegardless() } else { w.orderOut(nil) }
        }
        for p in pills {
            if showingDesktop && !peeking { p.orderFrontRegardless() } else { p.orderOut(nil) }
        }
    }

    /// The Desktop button: fade the calendar away to uncover the real Finder desktop.
    private func setShowingDesktop(_ on: Bool) {
        guard on != showingDesktop else { return }
        showingDesktop = on
        if on {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                self.windows.forEach { $0.animator().alphaValue = 0 }
            }, completionHandler: {
                Task { @MainActor in
                    self.refreshVisibility()
                    self.windows.forEach { $0.alphaValue = 1 }
                }
            })
        } else {
            windows.forEach { $0.alphaValue = 0 }
            refreshVisibility()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                self.windows.forEach { $0.animator().alphaValue = 1 }
            }
        }
    }

    @objc private func toggleDesktop() { setShowingDesktop(!showingDesktop) }

    /// A click on the gallery widget (bigdesktopcalendar://show). Opening the app already puts the calendar back
    /// on the desktop; if it was already running, bring it into view so the click does something.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == "bigdesktopcalendar" }),
              Date().timeIntervalSince(launchedAt) > 2 else { return }
        if showingDesktop { setShowingDesktop(false) }
        else if !peeking { togglePeek() }
    }

    /// Drops a peek right away (switching apps, Esc, opening Settings), whatever the key debounce says.
    func endPeek() {
        guard peeking else { return }
        peeking = false
        lastPeekToggle = Date()
        refreshVisibility()
    }

    /// ⌃⌥C: lift the calendar over every window, and drop it back.
    @objc func togglePeek() {
        // One key press can arrive twice (system shortcut + in-app key); count it once.
        guard Date().timeIntervalSince(lastPeekToggle) > 0.3 else { return }
        lastPeekToggle = Date()
        peeking.toggle()
        if peeking {
            windows.forEach { $0.alphaValue = 0 }
            refreshVisibility()
            NSApp.activate(ignoringOtherApps: true)
            let mouse = NSEvent.mouseLocation
            (windows.first { $0.frame.contains(mouse) } ?? windows.first)?.makeKey()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                self.windows.forEach { $0.animator().alphaValue = 1 }
            }
        } else {
            refreshVisibility()
        }
    }

    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in delegate.togglePeek() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: 0x4243_414C, id: 1), GetApplicationEventTarget(), 0, &hotKeyRef)
        hotKeyRegistered = status == noErr
        store.peekShortcutAvailable = hotKeyRegistered
        NSLog("Big Desktop Calendar: ⌃⌥C hotkey %@ (status %d)", hotKeyRegistered ? "registered" : "NOT registered", status)
    }

    private func wallpaper(for screen: NSScreen) -> (CGImage?, WallpaperTint?) {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let image = CIImage(contentsOf: url), image.extent.width > 0 else { return (nil, nil) }
        let scale = 900 / image.extent.width
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 22).cropped(to: small.extent)
        let context = CIContext()
        let cg = context.createCGImage(blurred, from: blurred.extent)

        var px = [UInt8](repeating: 0, count: 4)
        if let avg = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: small, kCIInputExtentKey: CIVector(cgRect: small.extent)])?.outputImage {
            context.render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        }
        let base = NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        let tint = WallpaperTint(
            accent: Color(nsColor: NSColor(hue: h, saturation: max(0.45, min(sat * 1.6, 0.8)), brightness: 0.95, alpha: 1)),
            shade: Color(nsColor: NSColor(hue: h, saturation: min(sat, 0.5), brightness: 0.14, alpha: 1)))
        return (cg, tint)
    }

    // MARK: Menus

    @objc private func goToToday() { store.goToToday() }

    @objc private func toggleAlign() { store.alignWeekdays.toggle() }

    @objc private func pickTheme(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String, let t = ThemeID(rawValue: id) { store.pickTheme(t) }
    }

    @objc private func find() {
        store.searchActive = true
        NotificationCenter.default.post(name: .bigCalendarFind, object: nil)
    }

    /// Looks for a new version now and shows what it finds; an update installs and relaunches right away.
    @objc private func checkForUpdates() {
        endPeek()
        NSApp.activate(ignoringOtherApps: true)
        updater.checkForUpdates(nil)
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Big Desktop Calendar")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu == statusItem.menu else { return }
        menu.removeAllItems()
        let peekTitle = peeking ? "Drop Calendar Back" : (hotKeyRegistered ? "Peek Over Windows" : "Peek Over Windows (⌃⌥C is taken by another app)")
        let peek = menu.addItem(withTitle: peekTitle, action: #selector(togglePeek), keyEquivalent: "c")
        peek.keyEquivalentModifierMask = [.control, .option]
        peek.target = self
        menu.addItem(withTitle: showingDesktop ? "Show Calendar" : "Show Desktop", action: #selector(toggleDesktop), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Go to Today", action: #selector(goToToday), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",").target = self

        let themeItem = menu.addItem(withTitle: "Theme", action: nil, keyEquivalent: "")
        let themes = NSMenu()
        for t in ThemeID.allCases {
            let item = themes.addItem(withTitle: t.name, action: #selector(pickTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = t.rawValue
            item.state = store.theme == t ? .on : .off
        }
        themeItem.submenu = themes
        let align = menu.addItem(withTitle: "Line Up Weekends in Columns", action: #selector(toggleAlign), keyEquivalent: "")
        align.target = self
        align.state = store.alignWeekdays ? .on : .off

        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLoginItem), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Remove from Desktop…", action: #selector(confirmRemove), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit Big Desktop Calendar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func confirmRemove() {
        endPeek()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Remove Big Desktop Calendar from your desktop?"
        alert.informativeText = "Your notes, stickers, and events are kept. To put it back just as it was, open Big Desktop Calendar from your Applications folder or Spotlight, or click its widget (add it from Edit Widgets)."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { removeFromDesktop() }
    }

    /// Takes the calendar off the desktop and keeps it off (no reopening at login) until it's opened
    /// again. Nothing saved is touched, so it comes back exactly as it was.
    func removeFromDesktop() {
        if SMAppService.mainApp.status == .enabled {
            UserDefaults.standard.set(true, forKey: "reEnableLoginOnReturn")
            try? SMAppService.mainApp.unregister()
        }
        NSApp.terminate(nil)
    }

    /// Hidden main menu so Cmd-C / Cmd-V / Cmd-Z / Cmd-F work while the calendar is in front.
    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu!.addItem(withTitle: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",").target = self
        appItem.submenu!.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        appItem.submenu!.addItem(withTitle: "Quit Big Desktop Calendar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z").keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Find", action: #selector(find), keyEquivalent: "f").target = self
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}
