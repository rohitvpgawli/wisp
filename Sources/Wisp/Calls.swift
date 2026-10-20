import AppKit
import CoreAudio
import EventKit
import SwiftUI
import WispCore

/// Notices when a call app starts using the microphone (Core Audio's process list, macOS 14.2+), so Wisp can offer to take
/// notes. Checked every 1.5 s, a handful of property reads; Wisp's own use of the microphone never counts.
@MainActor final class CallWatch {
    static let enabledKey = "notesOfferOnCalls"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) == nil || UserDefaults.standard.bool(forKey: enabledKey) }
    /// A call app started using the microphone: its name and bundle ID. Once per call.
    var onStart: ((String, String) -> Void)?
    /// It stopped: the call is over.
    var onEnd: ((String) -> Void)?
    private var active: [String: String] = [:]
    private var timer: Timer?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    private func look() {
        guard Self.enabled else { active = [:]; return }
        let now = Self.callsUsingMicrophone()
        for (name, id) in now where active[name] == nil { onStart?(name, id) }
        for name in active.keys where now[name] == nil { onEnd?(name) }
        active = now
    }

    /// Call apps using the microphone right now, by name, with the bundle ID of the process that's using it.
    static func callsUsingMicrophone() -> [String: String] {
        var calls: [String: String] = [:]
        for process in audioProcesses() where uint(process, kAudioProcessPropertyIsRunningInput) == 1 {
            guard let id = bundleID(process), let name = CallApps.name(forBundleID: id) else { continue }
            calls[name] = id
        }
        return calls
    }

    private static func audioProcesses() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }

    private static func uint(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func bundleID(_ object: AudioObjectID) -> String? {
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
        let view = CallOfferView(app: app, icon: Self.icon(app: app, bundleID: bundleID),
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
        app = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 }) { [panel] in
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }

    /// The call app's own icon: helpers (Chrome's, Safari's GPU process, FaceTime's call service) use the app's.
    private static func icon(app: String, bundleID: String) -> NSImage? {
        let main = ["FaceTime": "com.apple.FaceTime", "Safari": "com.apple.Safari", "Chrome": "com.google.Chrome"][app] ?? bundleID
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: main) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    #if DEBUG
    /// `-WispSnapshotCallOffer <dir>`: the card for an app call and a browser call, light and dark, then quit.
    static func snapshot(to folder: String) {
        for (app, id) in [("Zoom", "us.zoom.xos"), ("Chrome", "com.google.Chrome")] {
            for dark in [false, true] {
                let view = CallOfferView(app: app, icon: icon(app: app, bundleID: id), start: {}, dismiss: {})
                    .frame(width: size.width, height: size.height)
                    .background(Color(nsColor: dark ? .windowBackgroundColor : .white), in: RoundedRectangle(cornerRadius: radius))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("call-offer-\(app.lowercased())\(dark ? "-dark" : "").png"))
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
