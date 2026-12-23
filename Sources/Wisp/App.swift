import SwiftUI
import AppKit
import Combine
import AVFoundation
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
    private var notesItem: NSMenuItem!
    private var launcherItem: NSMenuItem!
    private var capsule: CapsuleController?
    private var notesWidget: NotesWidgetController?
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
    /// Whether the pointer was over the notch on the last mouse move, so the pill wakes once per visit.
    private var overNotch = false
    /// At rest on a screen with a notch the window stays up, drawn as just the camera housing (`rest(on:)`).
    private var isResting = false
    /// A two-finger swipe over the notch: how far the fingers have moved down (negative: up), and whether it already acted.
    private var swipe: CGFloat = 0
    private var swipeDone = false
    #if DEBUG
    private var renderingOffscreen = false
    #endif
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Runs beside the person's own Wisp, so it comes before the one-copy check.
        if let report = UserDefaults.standard.string(forKey: "WispPasteTest") { NSApp.setActivationPolicy(.accessory); Task { await PasteTest.run(report: report) }; return }
        #endif
        // A second copy would fail to register the shortcut and confuse permissions. Hand off to the running one.
        let me = ProcessInfo.processInfo.processIdentifier
        if let bundleID = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: { $0.processIdentifier != me }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        Support.shared.start()
        Updates.shared.start()
        Log.app.notice("Launched \(Bundle.main.bundlePath, privacy: .public); Accessibility trusted: \(Insertion.trusted, privacy: .public)")
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Wisp")
        let menu = NSMenu()
        dictateItem = menu.addItem(withTitle: "Start Dictation", action: #selector(toggle), keyEquivalent: "")
        dictateItem.target = self
        notesItem = menu.addItem(withTitle: "Start Notetaker", action: #selector(toggleNotes), keyEquivalent: "")
        notesItem.target = self
        menu.addItem(withTitle: "Import a Recording…", action: #selector(importRecording), keyEquivalent: "").target = self
        launcherItem = menu.addItem(withTitle: "Hide Bottom Launcher", action: #selector(toggleLauncher), keyEquivalent: "")
        launcherItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Welcome Guide…", action: #selector(openGuide), keyEquivalent: "").target = self
        if Updates.shared.isAvailable { menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "").target = self }
        menu.addItem(withTitle: "Share Wisp…", action: #selector(shareWisp), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Send Feedback…", action: #selector(sendFeedback), keyEquivalent: "").target = self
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
            MainActor.assumeIsolated { self?.wakeOnHover(); self?.updateMousePassThrough() }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.wakeOnHover(); self?.updateMousePassThrough(); return event
        }
        // The window only takes scrolls while the pointer is over the drawn notch, so these are swipes on it.
        NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            guard let self, event.window === self.hud else { return event }
            self.handleSwipe(event)
            return event
        }
        model.$phase.sink { [weak self] phase in
            self?.dictateItem.title = [.preparing, .listening].contains(phase) ? "Finish Dictation" : "Start Dictation"
        }.store(in: &subscriptions)
        model.notetaker.$state.sink { [weak self] state in
            switch state {
            case .recording, .starting: self?.notesItem.title = "Stop Notetaker"
            case .transcribing, .writing, .review, .saving: self?.notesItem.title = "Show Meeting Notes"
            default: self?.notesItem.title = "Start Notetaker"
            }
        }.store(in: &subscriptions)
        dictateItem.toolTip = "Hold \(Hotkeys.pushToTalkKey) to talk, or press \(Hotkeys.continuousLabel) for continuous dictation."
        model.notetaker.$showLauncher.sink { [weak self] shown in
            self?.launcherItem.title = shown ? "Hide Bottom Launcher" : "Show Bottom Launcher"
        }.store(in: &subscriptions)
        notesItem.toolTip = "Shortcut: \(Hotkeys.notesLabel)"
        hotkeys.onPushToTalk = { [weak self] in self?.model.startPushToTalk() }
        hotkeys.onPushToTalkRelease = { [weak self] in self?.model.releasePushToTalk() }
        hotkeys.onContinuous = { [weak self] in self?.model.toggleContinuous() }
        hotkeys.onKeyWhileTalking = { [weak self] in self?.model.keyWhileTalking() }
        hotkeys.onNotesPress = { [weak self] in self?.model.toggleNotes() }
        hotkeys.onCommandPress = { [weak self] in self?.model.commandPress() }
        hotkeys.onCommandRelease = { [weak self] in self?.model.commandRelease() }
        // Esc ends a session and rests in the idle pill; pressed again while idle, it tucks the pill away.
        hotkeys.onCancel = { [weak self] in
            guard let model = self?.model else { return }
            if model.phase != .ready { model.cancel() } else if model.idleVisible { model.hideIdle() }
        }
        hotkeys.install()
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
        if UserDefaults.standard.bool(forKey: "WispNotesEval") { notesEval(); return }
        if let path = UserDefaults.standard.string(forKey: "WispImportEval") { importEval(path); return }
        if let path = UserDefaults.standard.string(forKey: "WispVoicesEval") { VoiceModel.eval(path); return }
        if let directory = UserDefaults.standard.string(forKey: "WispMixTest") { mixTest(in: directory); return }
        if let directory = UserDefaults.standard.string(forKey: "WispSnapshotPages") { snapshotPages(to: directory); return }
        if let directory = UserDefaults.standard.string(forKey: "WispSnapshotAnalytics") { snapshotAnalytics(to: directory); return }
        if let directory = UserDefaults.standard.string(forKey: "WispSnapshotOnboarding") { snapshotOnboarding(to: directory); return }
        if let directory = UserDefaults.standard.string(forKey: "WispSnapshotCapsule") { snapshotCapsule(to: directory); return }
        #endif
        capsule = CapsuleController(model: model, notetaker: model.notetaker)
        notesWidget = NotesWidgetController(notetaker: model.notetaker)
        model.notetaker.onOpenNote = { [weak self] id in
            NotesLibrary.shared.selected = id
            self?.model.requestedTab = "Notes"
            self?.openWindow()
        }
        // An email typed in the guide while offline goes out on a later launch (StayInTouch.swift).
        Task { await StayInTouch.sendPending() }
        // Until the welcome guide is finished, every launch reopens it where it was left.
        if !model.onboarded {
            openWindow()
        } else {
            // Launching activates Wisp even with no window. Hand focus straight back so the shortcut targets your app.
            NSApp.hide(nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.hotkeys.resetFnGesture()
                self?.model.cancel(); self?.model.hideIdle()
                // Audio stops while asleep; end the meeting cleanly so it becomes a draft.
                if self?.model.notetaker.isRecording == true { await self?.model.notetaker.stop() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.activeScreen = nil; self?.updatePanel() }
        }
    }
    func showPanel() {
        // Follow the pointer, so the notch appears on the display you're working on.
        if activeScreen == nil || isResting { activeScreen = Self.screenUnderPointer() ?? activeScreen ?? NSScreen.main }
        updatePanel()
    }
    func updatePanel() {
        guard model.phase != .ready || model.isPreview || model.idleVisible || model.notesActive else { hidePanel(); return }
        guard let screen = activeScreen ?? NSScreen.main else { return }
        isResting = false
        place(on: screen)
    }
    /// The screen the pointer is on. `NSMouseInRect` counts a screen's top edge, where the pointer sits when pushed against it;
    /// `NSRect.contains` doesn't, which made hovering the notch miss.
    static func screenUnderPointer() -> NSScreen? {
        NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
    }
    private func place(on screen: NSScreen) {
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
        // Margins around the shape leave room for the listening glow to spill past the edge.
        let margin = HUDView.glowMargin, top = HUDView.glowTop(attached: attached)
        setFrame(CGSize(width: panelWidth + 2 * margin, height: top + headerHeight + HUDView.maxBodyHeight(width: panelWidth) + margin))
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
    /// With a notch to rest in, fold into it (`rest(on:)`). Otherwise fade out, then remove the window, unless something
    /// asked it to show again meanwhile.
    private func hidePanel() {
        if let screen = restingScreen() { rest(on: screen); return }
        isResting = false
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
    /// The notched screen to rest on: the current one if it has a notch, else any that does (none with the lid closed).
    private func restingScreen() -> NSScreen? {
        if let screen = activeScreen, screen.safeAreaInsets.top > 0 { return screen }
        return NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
    }
    /// At rest the window stays up, drawn as exactly the camera housing: nothing on the menu bar, nothing covering its
    /// items, and hovering, clicking or swiping the notch always reaches it. Removing the window and waking it from a
    /// mouse monitor missed hovers at the screen's top edge and could bring the pill back tucked out of sight.
    private func rest(on screen: NSScreen) {
        hideGeneration += 1   // a fade-out under way must not remove the window
        isResting = true
        activeScreen = screen
        if model.tucked { model.tucked = false }
        if !model.folded { model.folded = true }
        place(on: screen)
    }
    /// Two fingers down on the notch bring the resting pill out; two fingers up fold it away.
    private func handleSwipe(_ event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { swipe = 0; swipeDone = false }
        guard model.phase == .ready, !model.notesActive, !model.isPreview, HUDView.isCompact(model) else { return }
        // Positive when the fingers move down, whichever way scrolling is set to go.
        swipe += event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        guard !swipeDone, abs(swipe) > 24 else { return }
        swipeDone = true
        HUDView.haptic()
        if swipe > 0 { model.tucked = false; model.showIdle() } else if model.idleVisible { model.hideIdle() }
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
        updateTuck()
        let inside = NSMouseInRect(NSEvent.mouseLocation, visibleRect(), false)
        if hud.ignoresMouseEvents == inside { hud.ignoresMouseEvents = !inside }
    }
    /// The resting pill hides a minute after it shows. Reaching the notch (or the top center of a screen without one)
    /// brings it back for another minute.
    private func wakeOnHover() {
        guard model.phase == .ready, !model.isPreview, !model.notesActive else { overNotch = false; return }
        let pointer = NSEvent.mouseLocation
        guard let screen = Self.screenUnderPointer() else { overNotch = false; return }
        var center = screen.frame.midX, half: CGFloat = 75, band: CGFloat = 4
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            center = (left.maxX + right.minX) / 2; half = (right.minX - left.maxX) / 2; band = screen.safeAreaInsets.top
        }
        let over = abs(pointer.x - center) <= half && pointer.y >= screen.frame.maxY - band
        // Reaching the notch always brings the wings out, even if they were tucked when the pill last folded away.
        if over && !overNotch { model.tucked = false; model.showIdle() }
        overNotch = over
    }
    /// Beside a notch the resting pill's wings sit on the menu bar, over the first items on each side. While the pointer is
    /// in the menu bar outside the camera, they tuck behind it and let clicks through; they come back once it leaves the bar.
    private func updateTuck() {
        #if DEBUG
        if renderingOffscreen { return }
        #endif
        guard let screen = activeScreen, !isResting else { return }
        let pointer = NSEvent.mouseLocation
        let inBar = attached && pointer.x >= screen.frame.minX && pointer.x <= screen.frame.maxX && pointer.y >= panelTop - headerHeight
        let overCamera = abs(pointer.x - panelCenter) <= cameraWidth / 2
        // Once tucked, stay tucked anywhere in the bar, so crossing the notch doesn't flap the wings open and shut.
        let tucked = inBar && (model.tucked || !overCamera)
        if model.tucked != tucked { model.tucked = tucked }
    }
    private func setFrame(_ size: CGSize) {
        var origin = NSPoint(x: panelCenter - size.width / 2, y: panelTop + HUDView.glowTop(attached: attached) - size.height)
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
        // -WispSnapshotHeight renders taller pages, e.g. all of Settings.
        let height = UserDefaults.standard.double(forKey: "WispSnapshotHeight")
        let canvas = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: House.defaultSize.width, height: height > 0 ? height : House.defaultSize.height), styleMask: [.borderless], backing: .buffered, defer: false)
        canvas.contentView = NSHostingView(rootView: MainView(model: model))
        canvas.orderFrontRegardless()
        let day: TimeInterval = 86_400, now = Date()
        NotesLibrary.shared.preview([
            SavedNote(id: "1", title: "Mobile launch moves to Friday", startedAt: now - 2 * 3600, duration: 1840, source: "Google Meet",
                      document: "Summary\n- QA found two crash bugs in checkout on older Android phones\n- Launch moves from Thursday to Friday\n\nDecisions\n- Ship Friday after a QA sign-off\n\nAction items\n- Priya: fix the checkout crash, Wednesday\n- You: tell marketing about the new date\n\nTranscript\nOthers: QA found two crash bugs in checkout on older Android phones.\n\nYou: Then let’s move the launch to Friday and give them two more days.",
                      audio: [], savedAt: now),
            SavedNote(id: "2", title: "Pricing review with finance", startedAt: now - day, duration: 2710, source: "Zoom",
                      document: "Summary\n- Pro plan goes to $12 a month from January", audio: ["Recording.m4a"], savedAt: now),
            SavedNote(id: "3", title: "Hiring plan for Q1", startedAt: now - 3 * day, duration: 960, source: "Desktop",
                      document: "Summary\n- Two engineers and one designer before March", audio: [], savedAt: now),
        ])
        Task { @MainActor in
            for tab in ["Home", "Notes", "Note", "Dictionary", "Settings", "Support", MainView.noSubscriptions] {
                if tab == "Note" { NotesLibrary.shared.selected = "1" }
                model.requestedTab = tab == "Note" ? "Notes" : tab
                try? await Task.sleep(for: .seconds(1.5))
                guard let view = canvas.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("page-\(tab.lowercased()).png"))
            }
            NSApp.terminate(nil)
        }
    }
    /// Writes a 3 s tone as "You" and a 2 s tone starting at 2 s as "Others" (16 kHz AAC, like a meeting), mixes them, and prints the result.
    private func mixTest(in directory: String) {
        let folder = URL(fileURLWithPath: directory)
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        func write(_ name: String, silence: Double, tone: Double, hz: Float) throws {
            let file = try AVAudioFile(forWriting: folder.appendingPathComponent(name), settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1], commonFormat: .pcmFormatFloat32, interleaved: false)
            let frames = AVAudioFrameCount((silence + tone) * 16_000)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
            buffer.frameLength = frames
            for i in Int(silence * 16_000)..<Int(frames) { buffer.floatChannelData![0][i] = 0.6 * sin(Float(i) * 2 * .pi * hz / 16_000) }
            try file.write(from: buffer)
        }
        Task { @MainActor in
            do {
                try write("You.m4a", silence: 0, tone: 3, hz: 440)
                try write("Others.m4a", silence: 2, tone: 2, hz: 660)
                let files = await Recording.mix(in: folder)
                let mixed = try AVAudioFile(forReading: folder.appendingPathComponent(Recording.name))
                let buffer = AVAudioPCMBuffer(pcmFormat: mixed.processingFormat, frameCapacity: AVAudioFrameCount(mixed.length))!
                try mixed.read(into: buffer)
                let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
                func peak(_ from: Double, _ to: Double) -> Float { samples[Int(from * 16_000)..<min(samples.count, Int(to * 16_000))].map(abs).max() ?? 0 }
                print("files:", files, "left:", (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
                print(String(format: "length %.2fs, peak 0.5-1.5s %.2f (You only), 2.2-2.8s %.2f (both), 3.3-3.8s %.2f (Others only)", Double(mixed.length) / 16_000, peak(0.5, 1.5), peak(2.2, 2.8), peak(3.3, 3.8)))
            } catch { print("mix test failed:", error) }
            NSApp.terminate(nil)
        }
    }
    /// Imports a recording the way the app does (in a scratch folder, so no draft is left behind), prints progress and the draft, then quits.
    private func importEval(_ path: String) {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("WispImportEval-\(UUID().uuidString)")
        Notetaker.meetingsFolder = scratch
        NotesLibrary.folder = scratch.appendingPathComponent("Notes")
        setvbuf(stdout, nil, _IOLBF, 0)
        let notetaker = model.notetaker
        var shown = -10
        notetaker.$state.sink { state in
            switch state {
            case .transcribing(_, let percent) where percent >= shown + 10: shown = percent; print("transcribing \(percent)%")
            case .starting(let message): print(message)
            case .writing: print("writing notes…")
            case .failed(let message): print("failed: \(message)")
            default: break
            }
        }.store(in: &subscriptions)
        Task { @MainActor in
            let start = ContinuousClock.now
            await notetaker.importRecording(URL(fileURLWithPath: path), languages: model.languages)
            print("== \(ContinuousClock.now - start), languages \(model.languages)")
            if let draft = notetaker.draft {
                let folder = scratch.appendingPathComponent(draft.folder)
                let sizes = draft.audio.map { name -> String in
                    let bytes = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int) ?? 0
                    return "\(name) (\(String(format: "%.1f", Double(bytes) / 1_000_000)) MB)"
                }
                print("recorded \(draft.startedAt.formatted()) · \(Notetaker.durationLabel(draft.duration)) · attachments: \(sizes.isEmpty ? "none" : sizes.joined(separator: ", "))")
                print("left in the session folder: \((try? FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()) ?? [])")
                print(draft.title + "\n\n" + draft.document)
                // Then Save, as the widget does, into a scratch Notes library, and read it back as the Notes tab would.
                notetaker.destination = .wisp
                await notetaker.save()
                let library = NotesLibrary.shared
                library.load()
                if let note = library.notes.first {
                    let saved = NotesLibrary.folder.appendingPathComponent(note.id)
                    print("== saved in Wisp: \(note.title) | \(NotesLibrary.metadata(note.startedAt, note.duration, note.source)) | audio \(note.audio)")
                    print("note folder: \((try? FileManager.default.contentsOfDirectory(atPath: saved.path).sorted()) ?? []), meeting folder left: \(FileManager.default.fileExists(atPath: folder.path))")
                } else { print("== not saved: \(notetaker.problem ?? "no note in the library")") }
            } else { print("(no draft)") }
            notetaker.discard()
            try? FileManager.default.removeItem(at: scratch)
            NSApp.terminate(nil)
        }
    }
    /// Writes notes for a sample meeting (and a long one, to exercise condensing) and prints them. Nothing is saved to Notes.
    private func notesEval() {
        let meeting: [MeetingNotes.Line] = [
            .init(speaker: .me, start: 0, text: "Okay, thanks for joining. Quick sync on the mobile launch."),
            .init(speaker: .them, start: 4, text: "Sure. So QA found two crash bugs in the checkout flow yesterday, both on older Android phones."),
            .init(speaker: .me, start: 11, text: "Can those be fixed before Thursday?"),
            .init(speaker: .them, start: 14, text: "Priya thinks one is a quick fix, the other needs a day. I'd say we move the launch to Friday to be safe."),
            .init(speaker: .me, start: 22, text: "Okay, let's do Friday then. I'll tell marketing today and update the pricing page by Wednesday."),
            .init(speaker: .them, start: 29, text: "Great. Priya will send the build to QA tomorrow morning. Also, should we keep the beta banner?"),
            .init(speaker: .me, start: 35, text: "No, drop the beta banner for launch. Let's check in again Thursday at ten."),
        ]
        Task { @MainActor in
            let transcript = MeetingNotes.transcript(MeetingNotes.merge(meeting))
            for (name, lines) in [("short", transcript), ("long", Array(repeating: transcript, count: 14).flatMap { $0 })] {
                let start = ContinuousClock.now
                let notes = await NotesWriter.write(lines, locale: Locale(identifier: "en-US"))
                print("== \(name) (\(MeetingNotes.words(lines.joined(separator: " "))) words) in \(ContinuousClock.now - start)")
                if let notes { print(MeetingNotes.title(topic: notes.title, date: Date()) + "\n" + MeetingNotes.document(notes: notes, transcript: [])) } else { print("(no notes: model unavailable or failed)") }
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
        let canvas = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 760, height: 780), styleMask: [.borderless], backing: .buffered, defer: false)
        canvas.contentView = NSHostingView(rootView: AnalyticsView(model: model).padding(32).frame(width: 760, height: 780, alignment: .top).background(Color(nsColor: .windowBackgroundColor)))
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
    /// Renders the bottom launcher and the notes widget in each state off-screen over a wallpaper-like backdrop, then quits.
    private func snapshotCapsule(to directory: String) {
        capsule = nil; notesWidget = nil
        let notetaker = model.notetaker
        let hover = CapsuleHover()
        let backdrop = LinearGradient(colors: [Color(red: 0.25, green: 0.3, blue: 0.45), Color(red: 0.55, green: 0.45, blue: 0.5)], startPoint: .top, endPoint: .bottom)
        func canvas<V: View>(_ view: V, _ size: CGSize) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -30000, y: -30000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(backdrop))
            host.sizingOptions = []
            window.contentView = host
            window.orderFrontRegardless()
            return window
        }
        let launcher = canvas(CapsuleView(hover: hover, notetaker: notetaker, model: model), CapsuleView.size)
        let widget = canvas(NotesWidgetView(notetaker: notetaker).frame(width: NotesWidgetView.panelSize.width, height: NotesWidgetView.panelSize.height)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: NotesWidgetView.panelRadius, style: .continuous)).padding(20), CGSize(width: NotesWidgetView.panelSize.width + 40, height: NotesWidgetView.panelSize.height + 40))
        let since = Date().addingTimeInterval(-754)
        let heard: [MeetingNotes.Line] = [
            .init(speaker: .me, start: 0, text: "Okay, quick sync on the mobile launch."),
            .init(speaker: .them, start: 4, text: "QA found two crash bugs in checkout on older Android phones. Priya thinks one is quick, the other needs a day."),
            .init(speaker: .me, start: 12, text: "Then let’s move the launch to Friday. I’ll tell marketing today."),
        ]
        let notes = MeetingNotes.Notes(title: "Mobile launch moves to Friday", summary: ["QA found two crash bugs in checkout on older Android phones", "Launch moves from Thursday to Friday"],
                                       decisions: ["Launch on Friday"], actions: ["You: tell marketing today", "Priya: send the build to QA tomorrow morning"])
        let draft = Notetaker.Draft(folder: "", startedAt: since, duration: 754, title: MeetingNotes.title(topic: notes.title, date: since),
                                    document: MeetingNotes.document(notes: notes, transcript: MeetingNotes.transcript(MeetingNotes.merge(heard))), audio: [Recording.name])
        typealias Case = (String, Notetaker.State, Bool, CapsuleHover.Target?, [MeetingNotes.Line], [MeetingNotes.Speaker: String], String, Notetaker.Draft?, Bool)
        let cases: [Case] = [
            ("0-rest", .idle, false, nil, [], [:], "", nil, false),
            ("1-hover-dictate", .idle, true, .dictate, [], [:], "", nil, false),
            ("2-hover-notes", .idle, true, .notes, [], [:], "", nil, false),
            ("3-recording", .recording(since: since), false, nil, heard, [.them: "Sounds good, I’ll let Priya"], "", nil, false),
            ("4-recording-open", .recording(since: since), true, .stop, heard, [.them: "Sounds good, I’ll let Priya"], "", nil, true),
            ("5-writing", .writing, false, nil, heard, [:], "Title: Mobile launch moves to Friday\nSummary:\n- QA found two crash bugs in checkout\n- Launch moves", nil, true),
            ("6-review", .review, false, nil, heard, [:], "", draft, true),
            ("7-saved", .saved(noteID: ""), false, nil, [], [:], "", nil, true),
            ("8-failed", .failed("Microphone access is off. Enable Wisp in System Settings → Privacy & Security → Microphone."), false, nil, [], [:], "", nil, false),
        ]
        Task { @MainActor in
            for (name, state, expanded, target, lines, live, writing, draft, open) in cases {
                notetaker.preview(state, lines: lines, live: live, writing: writing, draft: draft, expanded: open)
                hover.preview(expanded: expanded, target: target)
                try? await Task.sleep(for: .seconds(0.8))
                for (window, prefix) in [(launcher, "capsule"), (widget, "widget")] {
                    if prefix == "widget" && [.idle].contains(state) { continue }
                    guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(prefix)-\(name).png"))
                }
            }
            // A recording imported from a file: progress, then its draft (one voice, so no speaker labels).
            let recorded = heard.map { MeetingNotes.Line(speaker: .me, start: $0.start, text: $0.text) }
            let importedDraft = Notetaker.Draft(folder: "", startedAt: since, duration: 1812, title: MeetingNotes.title(topic: notes.title, date: since),
                                                document: MeetingNotes.document(notes: notes, transcript: MeetingNotes.transcript(MeetingNotes.merge(recorded)), notice: MeetingImport.notice(fileName: "Team sync.m4a")), audio: ["Team sync.m4a"])
            for (name, state, lines, draft) in [("5a-transcribing", Notetaker.State.transcribing(file: "Team sync.m4a", percent: 42), recorded, nil),
                                                ("5b-transcribing-start", .transcribing(file: "Team sync.m4a", percent: 3), [], nil),
                                                ("6a-review-imported", .review, recorded, Optional(importedDraft))] {
                notetaker.preview(state, lines: lines, draft: draft, expanded: true, importedFile: "Team sync.m4a")
                hover.preview(expanded: false, target: nil)
                try? await Task.sleep(for: .seconds(0.8))
                for (window, prefix) in [(launcher, "capsule"), (widget, "widget")] {
                    guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(prefix)-\(name).png"))
                }
            }
            // Dictating from the launcher: the pill with a stop button.
            notetaker.preview(.idle); hover.preview(expanded: true, target: .stop)
            model.phase = .listening; model.startedAt = Date().addingTimeInterval(-7)
            try? await Task.sleep(for: .seconds(0.8))
            if let view = launcher.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("capsule-9-dictating.png"))
            }
            NSApp.terminate(nil)
        }
    }
    /// Renders each welcome-guide step off-screen (light and dark) with this Mac's real permission state, then quits.
    private func snapshotOnboarding(to directory: String) {
        // The window as a first run opens it; it must fit a 13-inch screen.
        let wasOnboarded = model.onboarded
        model.onboarded = false
        let probe = makeMainWindow()
        probe.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        print("Welcome window \(probe.frame.size), minimum \(probe.contentMinSize), screen \(NSScreen.main?.visibleFrame.size ?? .zero)")
        probe.close(); model.onboarded = wasOnboarded
        let canvas = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: House.defaultSize.width, height: House.defaultSize.height), styleMask: [.borderless], backing: .buffered, defer: false)
        canvas.orderFrontRegardless()
        Task { @MainActor in
            for step in OnboardingStep.allCases {
                let size = OnboardingView.windowSize
                let host = NSHostingView(rootView: OnboardingView(model: model, step: step).frame(width: size.width, height: size.height))
                host.sizingOptions = []
                canvas.contentView = host
                canvas.setContentSize(size)
                for (suffix, appearance) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
                    canvas.appearance = NSAppearance(named: appearance)
                    try? await Task.sleep(for: .seconds(step == .speech ? 3 : 1.2))
                    guard let view = canvas.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("onboarding-\(step.rawValue)-\(step)\(suffix).png"))
                }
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
            // The listening glow over a light and a dark wallpaper (window captures don't draw blurs): the swell at
            // three moments of the waveform, quiet and in full voice.
            for (voiceName, voice) in [("quiet", 0.1), ("speaking", 0.9)] {
                for (frameName, phase) in [("a", 0.0), ("b", 1.7), ("c", 4.2)] {
                    for dark in [false, true] {
                        let margin = HUDView.glowMargin, size = CGSize(width: panelWidth, height: headerHeight + 76)
                        let outline = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 22, bottomTrailingRadius: 22, topTrailingRadius: 0, style: .continuous)
                        let view = ZStack {
                            NotchGlow(outline: outline, level: voice, pinned: (phase, voice))
                            outline.fill(.black)
                        }
                        .frame(width: size.width, height: size.height)
                        .frame(width: size.width + 2 * margin + 120, height: size.height + margin + 20, alignment: .top)
                        .background(LinearGradient(colors: dark ? [Color(white: 0.16), Color(red: 0.10, green: 0.11, blue: 0.16)]
                                                        : [Color(red: 0.66, green: 0.80, blue: 0.96), Color(red: 0.58, green: 0.74, blue: 0.94)],
                                                   startPoint: .top, endPoint: .bottom))
                        let renderer = ImageRenderer(content: view)
                        renderer.scale = 2
                        if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                            try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("glow-\(voiceName)-\(frameName)\(dark ? "-dark" : "").png"))
                        }
                    }
                }
            }
            model.audioLevel = 0
            // Wisp Notes recording: the compact red-waveform notch.
            model.cancel()
            model.notetaker.preview(.recording(since: Date()))
            model.notetaker.levels.set(0.7, for: .them)
            try? await Task.sleep(for: .seconds(1))
            capture("10-notes-recording")
            // Pointer in the menu bar: the wings tuck behind the camera, mid-way and then fully.
            model.tucked = true
            try? await Task.sleep(for: .milliseconds(120))
            capture("10-notes-tucking")
            try? await Task.sleep(for: .seconds(1))
            capture("10-notes-tucked")
            print("10-notes-tucked: \(Int(visibleRect().width))×\(Int(visibleRect().height))")
            model.tucked = false
            model.notetaker.preview(.idle)
            // The resting pill between sessions, wings out and tucked.
            try? await Task.sleep(for: .seconds(1))
            capture("11-resting")
            print("11-resting: \(Int(visibleRect().width))×\(Int(visibleRect().height))")
            model.tucked = true
            try? await Task.sleep(for: .milliseconds(120))
            capture("11-resting-tucking")
            try? await Task.sleep(for: .seconds(1))
            capture("11-resting-tucked")
            print("11-resting-tucked: \(Int(visibleRect().width))×\(Int(visibleRect().height))")
            model.tucked = false
            try? await Task.sleep(for: .seconds(0.5))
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
    @objc func sendFeedback() { Support.sendFeedback(model) }
    /// The share sheet opens once the menu has closed, under the menu bar icon (MoreQuietMachines.swift).
    @objc func checkForUpdates() { Updates.shared.checkNow() }
    @objc func shareWisp() {
        DispatchQueue.main.async { [weak self] in
            guard let button = self?.status.button else { ShareWisp.copyLink(); return }
            ShareWisp.showPicker(relativeTo: button)
        }
    }
    @objc func openGuide() {
        UserDefaults.standard.removeObject(forKey: OnboardingView.stepKey)
        model.onboarded = false; openWindow()
    }
    @objc func openWindow() {
        if window == nil {
            window = makeMainWindow()
            // The welcome guide uses a smaller window; finishing it opens the workspace at its own size, and replaying it shrinks back.
            onboardedWatch = model.$onboarded.dropFirst().removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] onboarded in
                guard let self, let window = self.window else { return }
                self.size(window, onboarding: !onboarded, animate: window.isVisible)
            }
        } else if !window.isVisible {
            size(window, onboarding: !model.onboarded, animate: false, keepSize: model.onboarded)
        }
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
    }
    private var onboardedWatch: AnyCancellable?
    func makeMainWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: House.defaultSize), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Wisp"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: RootView(model: model))
        // SwiftUI sets only the minimum size (RootView floors it per page); this delegate sets the size. With the default
        // options the welcome guide was measured at zero width, where every wrapped line stacks up, and the window
        // opened 4,240 pt tall, past the bottom of the screen.
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.setFrameAutosaveName("WispWindow")
        size(window, onboarding: !model.onboarded, animate: false, keepSize: model.onboarded)
        return window
    }
    /// Fits the window to the guide or the workspace, never larger than the screen it's on, and centred on it the first time.
    func size(_ window: NSWindow, onboarding: Bool, animate: Bool, keepSize: Bool = false) {
        let target = onboarding ? OnboardingView.windowSize : House.defaultSize
        let minimum = onboarding ? OnboardingView.minSize : House.minSize
        guard let screen = window.screen ?? Self.screenUnderPointer() ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        var frame = window.frame
        // A remembered workspace size is kept, unless it no longer fits this screen.
        let wanted = keepSize && window.frame.width >= minimum.width && window.frame.height >= minimum.height ? window.frame.size : target
        frame.size = NSSize(width: min(wanted.width, visible.width), height: min(wanted.height, visible.height))
        if keepSize && visible.contains(window.frame) && frame.size == window.frame.size { return }
        frame.origin = NSPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2)
        window.setFrame(frame, display: true, animate: animate)
    }
    @objc func toggle() { model.toggle() }
    @objc func toggleNotes() { model.toggleNotes() }
    @objc func toggleLauncher() { model.notetaker.showLauncher.toggle() }
    @objc func importRecording() { model.chooseRecording() }
    @objc func quit() { NSApp.terminate(nil) }
    private var quitting = false
    /// Every way out (menu, ⌘Q, logout, `osascript quit`): a meeting in progress becomes a draft that's waiting next launch.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !quitting else { return .terminateNow }
        model.cancel()
        guard model.notetaker.isBusy || model.notetaker.draft != nil else { return .terminateNow }
        quitting = true
        Task { await model.notetaker.prepareToQuit(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { openWindow(); return true }
}
