import SwiftUI
import AppKit
import Combine
import WispCore
import FoundationModels

typealias ViewState<Value> = SwiftUI.State<Value>

@main struct WispApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    let hotkeys = Hotkeys()
    var status: NSStatusItem!
    var hud: NSPanel!
    var window: NSWindow!
    private var subscriptions = Set<AnyCancellable>()
    private var activeScreen: NSScreen?
    private var dictateItem: NSMenuItem!
    // Panel geometry for the current screen. The window is always exactly as tall as what is drawn,
    // so the transparent area around the notch never swallows clicks meant for the app underneath.
    private var hostedKey = ""
    private var panelTop: CGFloat = 0
    private var panelCenter: CGFloat = 0
    private var panelWidth: CGFloat = 0
    private var headerHeight: CGFloat = 0
    private var cameraWidth: CGFloat = 150
    private var attached = false
    private var hideGeneration = 0
    #if DEBUG
    private var renderingOffscreen = false
    #endif
    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy would fail to register the shortcut and confuse permissions. Hand off to the running one.
        let me = ProcessInfo.processInfo.processIdentifier
        if let bundleID = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: { $0.processIdentifier != me }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        Log.app.notice("Launched \(Bundle.main.bundlePath, privacy: .public); Accessibility trusted: \(Insertion.trusted, privacy: .public)")
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Wisp")
        let menu = NSMenu()
        dictateItem = menu.addItem(withTitle: "Start Dictation", action: #selector(toggle), keyEquivalent: "")
        dictateItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Wisp", action: #selector(quit), keyEquivalent: "q").target = self
        // A plain, text-only menu: hide the icons macOS adds to standard items like Settings (macOS 27+).
        if #available(macOS 27, *) { menu.items.forEach { $0.preferredImageVisibility = .hidden } }
        status.menu = menu
        hud = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hud.isFloatingPanel = true
        hud.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        hud.backgroundColor = .clear; hud.isOpaque = false; hud.hasShadow = false
        hud.hidesOnDeactivate = false
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        model.showHUD = { [weak self] in self?.showPanel() }
        model.hideHUD = { [weak self] in self?.hidePanel() }
        model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateMousePassThrough() }
        }.store(in: &subscriptions)
        hud.acceptsMouseMovedEvents = true
        hud.ignoresMouseEvents = true
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMousePassThrough() }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.updateMousePassThrough(); return event
        }
        model.$phase.sink { [weak self] phase in
            self?.dictateItem.title = [.preparing, .listening].contains(phase) ? "Finish Dictation" : "Start Dictation"
        }.store(in: &subscriptions)
        model.$shortcut.sink { [weak self] shortcut in
            self?.dictateItem.toolTip = "Shortcut: \(shortcut.display)"
        }.store(in: &subscriptions)
        hotkeys.onPress = { [weak self] in self?.model.press() }
        hotkeys.onRelease = { [weak self] in self?.model.release() }
        // Esc ends a session and rests in the idle pill; pressed again while idle, it tucks the pill away.
        hotkeys.onCancel = { [weak self] in
            guard let model = self?.model else { return }
            if model.phase != .ready { model.cancel() } else if model.idleVisible { model.hideIdle() }
        }
        hotkeys.install()
        model.registerShortcut = { [weak self] in self?.hotkeys.register($0) ?? false }
        model.suspendShortcut = { [weak self] in self?.hotkeys.unregister() }
        if !hotkeys.register(model.shortcut) {
            Log.app.error("Shortcut registration failed for \(self.model.shortcut.display, privacy: .public)")
            model.message = "\(model.shortcut.display) is used by another app. Choose a new shortcut in Wisp Settings."
        }
        #if DEBUG
        // Development: `--args -WispPreview listening` shows a notch state without the microphone.
        if let state = UserDefaults.standard.string(forKey: "WispPreview"), let phase = Model.Phase(rawValue: state.capitalized) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.model.preview(phase) }
        }
        #endif
        // Say hello: rest in the notch for a moment so it's clear Wisp is running.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.model.phase == .ready, !self.model.isPreview else { return }
            self.model.showIdle()
        }
        #if DEBUG
        if let directory = UserDefaults.standard.string(forKey: "WispSnapshot") { snapshot(to: directory); return }
        if UserDefaults.standard.bool(forKey: "WispCleanupEval") { cleanupEval(); return }
        if let directory = UserDefaults.standard.string(forKey: "WispSnapshotPages") { snapshotPages(to: directory); return }
        if let directory = UserDefaults.standard.string(forKey: "WispSnapshotAnalytics") { snapshotAnalytics(to: directory); return }
        #endif
        if !UserDefaults.standard.bool(forKey: "hasOpenedWisp") {
            openWindow(); UserDefaults.standard.set(true, forKey: "hasOpenedWisp")
        } else {
            // Launching activates Wisp even with no window. Hand focus straight back so the shortcut targets your app.
            NSApp.hide(nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.model.cancel(); self?.model.hideIdle() } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.activeScreen = nil; self?.updatePanel() }
        }
    }
    func showPanel() {
        // Follow the pointer, so the notch appears on the display you're working on.
        if activeScreen == nil { activeScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main }
        updatePanel()
    }
    func updatePanel() {
        guard model.phase != .ready || model.isPreview || model.idleVisible else { hidePanel(); return }
        guard let screen = activeScreen ?? NSScreen.main else { return }
        attached = screen.safeAreaInsets.top > 0
        if attached, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            cameraWidth = max(150, right.minX - left.maxX)
        } else { cameraWidth = 150 }
        panelWidth = max(380, cameraWidth + 200)
        headerHeight = attached ? max(32, screen.safeAreaInsets.top) : 38
        panelTop = attached ? screen.frame.maxY : screen.visibleFrame.maxY - 8
        panelCenter = attached ? ((screen.auxiliaryTopLeftArea?.maxX ?? screen.frame.midX - cameraWidth / 2) + cameraWidth / 2) : screen.frame.midX
        let key = "\(panelWidth)|\(headerHeight)|\(cameraWidth)|\(attached)"
        if key != hostedKey {
            let host = NSHostingView(rootView: HUDView(model: model, width: panelWidth, headerHeight: headerHeight, cameraWidth: cameraWidth, attached: attached))
            host.sizingOptions = []
            hud.contentView = host
            hostedKey = key
        }
        hideGeneration += 1
        // The window never resizes while visible: resizing makes AppKit draw one stale frame, which reads as the
        // notch dropping a few pixels. All motion happens inside SwiftUI; clicks outside the drawn shape pass through.
        setFrame(CGSize(width: panelWidth, height: headerHeight + HUDView.maxBodyHeight(width: panelWidth)))
        if !(hud.isVisible && hud.alphaValue > 0) {
            hud.alphaValue = 0
            hud.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = reduceMotion ? 0.1 : 0.2
                hud.animator().alphaValue = 1
            }
        }
        updateMousePassThrough()
    }
    /// Fade out, then remove the window, unless something asked it to show again meanwhile.
    private func hidePanel() {
        guard hud.isVisible else { return }
        hideGeneration += 1
        let generation = hideGeneration
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0.1 : 0.22
            hud.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hideGeneration == generation else { return }
                self.hud.orderOut(nil); self.hud.alphaValue = 1; self.activeScreen = nil
            }
        })
    }
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The part of the window that is actually drawn right now.
    private func visibleRect() -> NSRect {
        let width = HUDView.layoutWidth(for: model, full: panelWidth, camera: cameraWidth, attached: attached)
        let height = headerHeight + HUDView.bodyHeight(for: model, width: panelWidth)
        return NSRect(x: panelCenter - width / 2, y: panelTop - height, width: width, height: height)
    }
    /// Only the drawn shape takes clicks; everywhere else the window is transparent to the mouse.
    private func updateMousePassThrough() {
        guard hud.isVisible else { return }
        let inside = visibleRect().contains(NSEvent.mouseLocation)
        if hud.ignoresMouseEvents == inside { hud.ignoresMouseEvents = !inside }
    }
    private func setFrame(_ size: CGSize) {
        var origin = NSPoint(x: panelCenter - size.width / 2, y: panelTop - size.height)
        #if DEBUG
        if renderingOffscreen { origin = NSPoint(x: -30000, y: -30000) }
        #endif
        let frame = NSRect(origin: origin, size: size)
        if hud.frame != frame { hud.setFrame(frame, display: true) }
    }
    #if DEBUG
    /// Renders the Dictionary and Settings tabs off-screen with two languages. Never persisted.
    private func snapshotPages(to directory: String) {
        model.persistenceDisabled = true
        model.languages = ["en-US", "hi-IN"]
        let canvas = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 920, height: 680), styleMask: [.borderless], backing: .buffered, defer: false)
        canvas.contentView = NSHostingView(rootView: MainView(model: model))
        canvas.orderFrontRegardless()
        Task { @MainActor in
            for tab in ["Dictionary", "Settings"] {
                model.requestedTab = tab
                try? await Task.sleep(for: .seconds(1.5))
                guard let view = canvas.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("page-\(tab.lowercased()).png"))
            }
            NSApp.terminate(nil)
        }
    }
    /// Runs smart cleanup over tricky sentences and prints before/after with timing, then quits.
    private func cleanupEval() {
        let cleaner = SmartCleanup()
        let samples = [
            // Today's recordings, as recognized
            "Hey, can you set up a meeting for me for this Friday? No scratch that. Make it Saturday.",
            "Hey, can we test this, um, and set up a meeting for this coming Thursday? No, Friday, make it Friday. Let's do Friday. And how about we move around certain things here and there and see, um, if it actually cancels out certain things.",
            "Wait, let's commit and um, end with a, um, sample prompt for Lyra.",
            // Same, with the correction joined to its sentence
            "Hey, can you set up a meeting for me for this Friday, no scratch that, make it Saturday.",
            "Hey, can we test this, um, and set up a meeting for this coming Thursday, no, Friday, make it Friday. Let's do Friday. And how about we move around certain things here and there and see, um, if it actually cancels out certain things.",
        ]
        Task { @MainActor in
            print("available:", cleaner.isAvailable)
            let model = SystemLanguageModel.default
            print("languages:", model.supportedLanguages.compactMap { $0.languageCode?.identifier }.sorted().joined(separator: " "))
            cleaner.prewarm()
            try? await Task.sleep(for: .seconds(2))
            for text in samples {
                let start = ContinuousClock.now
                let result = await cleaner.clean(text, locale: "en-US", timeout: .seconds(10))
                print("\(ContinuousClock.now - start)\n  in:  \(text)\n  out: \(result ?? "(kept original)")")
            }
            NSApp.terminate(nil)
        }
    }
    /// Renders the Analytics tab with five weeks of synthetic usage (light and dark), then quits. Never persisted.
    private func snapshotAnalytics(to directory: String) {
        model.persistenceDisabled = true
        var usage: [DayUsage] = []
        let calendar = Calendar.current
        for offset in 0..<36 where offset % 6 != 3 {
            let date = calendar.date(byAdding: .day, value: -offset, to: Date())!
            let words = 180 + (offset * 97 % 640) + (35 - offset) * 14
            Usage.add(words: words, speakingSeconds: Double(words) / 145 * 60, newDictation: true, fixes: words / 60, on: date, to: &usage)
            if offset % 2 == 0 { Usage.add(words: words / 3, speakingSeconds: Double(words / 3) / 150 * 60, newDictation: true, on: date, to: &usage) }
        }
        model.saved.usage = usage
        // Off-screen, at the width the Settings page gives it.
        let canvas = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 760, height: 440), styleMask: [.borderless], backing: .buffered, defer: false)
        canvas.contentView = NSHostingView(rootView: AnalyticsView(model: model).padding(32).frame(width: 760, height: 440, alignment: .top).background(Color(nsColor: .windowBackgroundColor)))
        canvas.orderFrontRegardless()
        Task { @MainActor in
            for (name, appearance) in [("analytics-light", NSAppearance.Name.aqua), ("analytics-dark", .darkAqua)] {
                canvas.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1.2))
                guard let view = canvas.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
            }
            NSApp.terminate(nil)
        }
    }
    /// Renders each notch state to PNG for visual review, then quits.
    private func snapshot(to directory: String) {
        renderingOffscreen = true
        func capture(_ name: String) {
            guard let view = hud.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        Task { @MainActor in
            let short = "Hey, running five minutes late."
            let long = "Let’s move the design review to Thursday at ten, and can you ask Priya to bring the updated onboarding flows and the pricing page drafts so we can walk through them together"
            let cases: [(String, Model.Phase, String?)] = [("0-idle", .ready, nil), ("1-listening-short", .listening, short), ("2-listening", .listening, nil), ("3-listening-long", .listening, long), ("4-finishing", .finishing, nil), ("5-review", .review, nil), ("6-recovery", .recovery, nil), ("7-delivered", .delivered, nil)]
            for (name, phase, text) in cases {
                model.preview(phase)
                if let text { model.transcript = text; model.volatileTail = "" }
                if phase == .recovery { model.isPreview = false; model.message = "You switched apps before Wisp could type. Your text is safe—copy it below." }
                if phase == .delivered { model.isPreview = false }
                if name == "2-listening" { model.justInserted = true; model.sentencesInserted = 2 }
                try? await Task.sleep(for: .seconds(1))
                try? await Task.sleep(for: .seconds(0.6))
                guard let view = hud.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
                print("\(name): \(Int(visibleRect().width))×\(Int(visibleRect().height))")
            }
            // Cleanup made visible: fillers crossed out live, then the receipt after insertion.
            model.preview(.listening)
            model.transcript = "Um, so I think, uh, we should ship the update on Friday"; model.volatileTail = " on Friday"
            try? await Task.sleep(for: .seconds(1))
            capture("8-live-fillers")
            model.transcript = ""; model.volatileTail = ""
            model.receipt = Receipt.marks(said: "Um, set up a meeting for Thursday. No, Friday. Scratch that, Saturday, budget three hundred dollars for Kubernetis.", inserted: "Set up a meeting for Saturday, budget $300 for Kubernetes.")
            try? await Task.sleep(for: .seconds(1))
            capture("9-receipt")
            // Glide check: a two-line transcript gains a third line; capture frames through the animation.
            model.preview(.listening)
            model.transcript = "Let’s move the design review to Thursday at ten, and can you ask Priya to bring"; model.volatileTail = ""
            try? await Task.sleep(for: .seconds(1))
            model.transcript += " the updated onboarding flows and the pricing page drafts"
            var elapsed = 0
            for ms in [0, 60, 140, 260, 500] {
                try? await Task.sleep(for: .milliseconds(ms - elapsed)); elapsed = ms
                guard let view = hud.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("glide-\(ms).png"))
            }
            NSApp.terminate(nil)
        }
    }
    #endif
    @objc func openSettings() { model.requestedTab = "Settings"; openWindow() }
    @objc func openWindow() {
        if window == nil {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Wisp"; window.titlebarAppearsTransparent = true
            window.minSize = NSSize(width: 820, height: 620); window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: MainView(model: model)); window.center()
            window.setFrameAutosaveName("WispPreferences")
        }
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
    }
    @objc func toggle() { model.toggle() }
    @objc func quit() { model.cancel(); NSApp.terminate(nil) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { openWindow(); return true }
}
