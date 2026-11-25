import AppKit
import CoreAudio
import EventKit
import SwiftUI
import WispCore

/// Notices when a call app starts using the microphone (Core Audio's process list, macOS 14.2+), so Wisp can offer to take
/// notes. Checked every 1.5 s, a handful of property reads; Wisp's own use of the microphone never counts. A browser counts
/// only once one of its windows shows a meeting service (Google Meet, Teams, Zoom…), read through Accessibility off the main
/// thread and checked again each time while it records, since the call's tab may not be in front yet.
@MainActor final class CallWatch {
    static let enabledKey = "notesOfferOnCalls"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) == nil || UserDefaults.standard.bool(forKey: enabledKey) }
    /// A call started: its name ("Zoom", "Google Meet") and the bundle ID of the app it runs in. Once per call.
    var onStart: ((String, String) -> Void)?
    /// That app stopped using the microphone: the call is over. Its bundle ID.
    var onEnd: ((String) -> Void)?
    /// Calls offered, by app bundle ID, until that app stops using the microphone.
    private var active: [String: String] = [:]
    private var checking = false
    private var timer: Timer?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    private func look() {
        guard Self.enabled else { active = [:]; return }
        let recording = Self.appsUsingMicrophone()
        for id in active.keys where recording[id] == nil { onEnd?(id) }
        active = active.filter { recording[$0.key] != nil }
        let new = recording.values.filter { active[$0.id] == nil }
        for app in new where !app.browser { found(app.name, in: app.id) }
        let browsers = new.filter(\.browser)
        guard !browsers.isEmpty, !checking else { return }
        checking = true
        Task { [weak self] in
            let calls = await Task.detached(priority: .utility) {
                browsers.compactMap { app in Self.windowTitles(of: app.id).flatMap { CallApps.call(app: app, titles: $0) }.map { (app.id, $0) } }
            }.value
            guard let self else { return }
            checking = false
            guard Self.enabled else { return }
            for (id, name) in calls { found(name, in: id) }
        }
    }

    private func found(_ name: String, in id: String) {
        guard active[id] == nil else { return }
        active[id] = name
        onStart?(name, id)
    }

    /// Call apps and browsers using the microphone right now, by app bundle ID.
    nonisolated static func appsUsingMicrophone() -> [String: CallApps.App] {
        var apps: [String: CallApps.App] = [:]
        for process in audioProcesses() where uint(process, kAudioProcessPropertyIsRunningInput) == 1 {
            guard let id = bundleID(process), let app = CallApps.app(forBundleID: id) else { continue }
            apps[app.id] = app
        }
        return apps
    }

    /// The titles of an app's windows through Accessibility (empty without it), with a short timeout so a busy browser
    /// can't hold the check up; nil when the app isn't running (Safari's WebKit process also serves other apps' web views).
    nonisolated static func windowTitles(of id: String) -> [String]? {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        guard !running.isEmpty else { return nil }
        guard AXIsProcessTrusted() else { return [] }
        return running.flatMap { app -> [String] in
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)
            var windows: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows) == .success,
                  let windows = windows as? [AXUIElement] else { return [] }
            return windows.compactMap { window in
                AXUIElementSetMessagingTimeout(window, 0.25)
                var title: CFTypeRef?
                guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) == .success else { return nil }
                return title as? String
            }
        }
    }

    nonisolated private static func audioProcesses() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }

    nonisolated private static func uint(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    nonisolated private static func bundleID(_ object: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

/// "Zoom call? Take notes": a small glass card at the top right, like the notes widget. It goes away on its own after
/// 30 s, when the call ends, or when notes start.
@MainActor final class CallOffer {
    private let panel = NotesPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let glass = NSGlassEffectView()
    private let hit = HitView(frame: .zero)
    private(set) var app: String?
    /// The bundle ID of the app the offered call runs in, so the offer goes when that call ends.
    private(set) var appID: String?
    private var timeout: Task<Void, Never>?
    static let size = CGSize(width: 340, height: 92)
    static let radius: CGFloat = 22

    init() {
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        glass.style = .regular
        glass.cornerRadius = Self.radius
        glass.autoresizingMask = [.width, .height]
        hit.radius = Self.radius
        hit.addSubview(glass)
        panel.contentView = hit
    }

    func show(app: String, bundleID: String, start: @escaping () -> Void) {
        self.app = app
        appID = bundleID
        let view = CallOfferView(app: app, icon: Self.icon(bundleID: bundleID),
                                 start: { [weak self] in self?.hide(); start() }, dismiss: { [weak self] in self?.hide() })
        let host = NotesHostingView(rootView: view)
        host.sizingOptions = []
        glass.contentView = host
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let frame = NSRect(x: area.maxX - Self.size.width - 16, y: area.maxY - Self.size.height - 16, width: Self.size.width, height: Self.size.height)
        panel.setFrame(frame, display: true)
        hit.frame = NSRect(origin: .zero, size: frame.size); glass.frame = hit.bounds
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        timeout?.cancel()
        timeout = Task { try? await Task.sleep(for: .seconds(30)); if !Task.isCancelled { hide() } }
        Log.app.info("Offered notes for a \(app, privacy: .public) call")
    }

    func hide() {
        timeout?.cancel(); timeout = nil
        guard app != nil else { return }
        app = nil; appID = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 }) { [panel] in
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }

    /// The call app's own icon (`CallApps` maps helpers to their app: Chrome's, Safari's GPU process, FaceTime's call service).
    private static func icon(bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    #if DEBUG
    /// `-WispSnapshotCallOffer <dir>`: the card for an app call and a browser call, light and dark, then quit.
    static func snapshot(to folder: String) {
        for (app, id) in [("Zoom", "us.zoom.xos"), ("Google Meet", "com.google.Chrome"), ("Chrome", "com.google.Chrome")] {
            for dark in [false, true] {
                let view = CallOfferView(app: app, icon: icon(bundleID: id), start: {}, dismiss: {})
                    .frame(width: size.width, height: size.height)
                    .background(Color(nsColor: dark ? .windowBackgroundColor : .white), in: RoundedRectangle(cornerRadius: radius))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("call-offer-\(app.lowercased().replacingOccurrences(of: " ", with: "-"))\(dark ? "-dark" : "").png"))
                }
            }
        }
    }
    #endif
}

struct CallOfferView: View {
    let app: String
    let icon: NSImage?
    let start: () -> Void
    let dismiss: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: "phone.fill").font(.system(size: 20)).foregroundStyle(WispStyle.accent) }
            }.frame(width: 36, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(CallApps.question(app: app)).font(.system(size: 13, weight: .semibold))
                Text("Wisp can take notes. Nothing leaves this Mac.").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            VStack(spacing: 6) {
                Button("Take notes", action: start).buttonStyle(SoftButtonStyle(prominent: true))
                Button("Not now", action: dismiss).buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(WispStyle.accent)
    }
}

/// The calendar event happening now, to name a meeting's note and tell the notes writer the topic and who was invited.
/// Off until the person turns it on in Settings, which is when macOS asks for Calendar access.
@MainActor enum MeetingCalendar {
    static let enabledKey = "notesUseCalendar"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) && authorized }
    static var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    private static let store = EKEventStore()

    /// Asks macOS for Calendar access (once; afterwards System Settings is the only way to change it).
    static func requestAccess() async -> Bool {
        if authorized { return true }
        do { return try await store.requestFullAccessToEvents() } catch {
            Log.app.error("Calendar access request failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    static func event(at date: Date) -> MeetingEvent.Event? {
        guard enabled else { return nil }
        let predicate = store.predicateForEvents(withStart: date.addingTimeInterval(-12 * 3600), end: date.addingTimeInterval(MeetingEvent.early), calendars: nil)
        let events = store.events(matching: predicate).map { event in
            MeetingEvent.Event(title: event.title ?? "", start: event.startDate, end: event.endDate,
                               attendees: (event.attendees ?? []).filter { !$0.isCurrentUser }.compactMap(\.name), allDay: event.isAllDay)
        }
        return MeetingEvent.pick(events, at: date)
    }
}
