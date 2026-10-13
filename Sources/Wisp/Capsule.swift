import SwiftUI
import AppKit
import Combine

/// Pointer state for the bottom launcher. The controller feeds it the pointer; the view reports where it drew things.
@MainActor final class CapsuleHover: ObservableObject {
    enum Target: Hashable { case surface, dictate, notes, stop }
    @Published private(set) var expanded = false
    @Published private(set) var target: Target?
    private(set) var regions: [Target: CGRect] = [:]
    private var point: CGPoint?

    func update(regions: [Target: CGRect]) { self.regions = regions; move(to: point) }

    /// `point` is in the view's coordinates (top-left origin), nil when the pointer is elsewhere.
    func move(to point: CGPoint?) {
        #if DEBUG
        if pinned { return }
        #endif
        self.point = point
        guard let point, let surface = regions[.surface] else { set(false, nil); return }
        // A generous zone around the small resting line, so it's easy to reach; once open, the open controls plus a margin.
        let zone = expanded ? surface.insetBy(dx: -14, dy: -12)
            : CGRect(x: surface.midX - 90, y: surface.maxY - 34, width: 180, height: 44)
        let inside = zone.contains(point)
        let hit = [Target.dictate, .notes, .stop].first { regions[$0]?.contains(point) == true }
        set(inside, hit)
    }

    /// Where the window must take clicks: the surface while it shows controls, nothing while it's only the resting line.
    func interactive(_ point: CGPoint) -> Bool {
        guard let surface = regions[.surface] else { return false }
        return expanded && surface.insetBy(dx: -14, dy: -12).contains(point)
    }

    func collapse() { set(false, nil) }
    #if DEBUG
    private var pinned = false
    func preview(expanded: Bool, target: Target?) { pinned = true; set(expanded, target) }
    #endif

    /// After this long at rest, the resting line fades to 90% transparent. Hovering brings it back.
    private static let dimDelay: Duration = .seconds(10)
    @Published private(set) var dimmed = false
    private var dimTimer: Task<Void, Never>?

    /// Starts the idle countdown: called when the launcher appears, and when the pointer leaves the controls.
    func wake() {
        dimmed = false
        dimTimer?.cancel()
        dimTimer = Task { [weak self] in
            try? await Task.sleep(for: Self.dimDelay)
            guard !Task.isCancelled else { return }
            self?.dimmed = true
        }
    }

    private func set(_ expanded: Bool, _ target: Target?) {
        if self.expanded != expanded {
            self.expanded = expanded
            if expanded { dimTimer?.cancel(); dimmed = false } else { wake() }
        }
        if self.target != target { self.target = target }
    }
}

private struct CapsuleRegions: PreferenceKey {
    static let defaultValue: [CapsuleHover.Target: CGRect] = [:]
    static func reduce(value: inout [CapsuleHover.Target: CGRect], nextValue: () -> [CapsuleHover.Target: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private extension View {
    func capsuleRegion(_ target: CapsuleHover.Target) -> some View {
        background { GeometryReader { Color.clear.preference(key: CapsuleRegions.self, value: [target: $0.frame(in: .named("capsule"))]) } }
    }
}

/// The launcher at the bottom of the screen: a faint glass line that opens into Dictate and Notetaker on hover,
/// and shows the notetaker's progress while it runs.
struct CapsuleView: View {
    static let size = CGSize(width: 360, height: 150)
    @ObservedObject var hover: CapsuleHover
    @ObservedObject var notetaker: Notetaker
    @ObservedObject var model: Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.1) }
    /// The outgoing state leaves almost at once and the new one fades in just after, so two states never overlap
    /// mid-animation (a cross-fade at different sizes read as ghosted, doubled buttons).
    private var swap: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.96, anchor: .bottom)).animation(.easeOut(duration: 0.16).delay(0.05)),
                    removal: .opacity.animation(.linear(duration: 0.05)))
    }

    var body: some View {
        VStack(spacing: 7) {
            Spacer(minLength: 0)
            if let tip = tooltip {
                Text(tip).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).lineLimit(1).fixedSize()
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background { CapsuleGlass(radius: 13) }
                    .allowsHitTesting(false).transition(swap)
            }
            surface
        }
        .padding(.bottom, 6)
        .frame(width: Self.size.width, height: Self.size.height)
        .coordinateSpace(name: "capsule")
        .onPreferenceChange(CapsuleRegions.self) { hover.update(regions: $0) }
        .environment(\.colorScheme, .dark)
        .tint(WispStyle.accent)
        .animation(spring, value: hover.expanded)
        .animation(spring, value: notetaker.state)
        .animation(spring, value: model.active)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hover.target)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: hover.dimmed)
    }

    @ViewBuilder private var surface: some View {
        Group {
            switch notetaker.state {
            case .recording(let since): recordingPill(since).transition(swap)
            case .starting(let status): statusPill(status, spinner: true).transition(swap)
            case .transcribing(_, let percent): statusPill("Transcribing… \(percent)%", spinner: true).transition(swap)
            case .writing: statusPill("Writing notes…", spinner: true).transition(swap)
            case .failed(let message): failedCard(message).transition(swap)
            // Review and saving happen in the notes widget; the launcher stays available.
            case .idle, .review, .saving, .saved:
                if model.active && !model.isPreview { dictationPill.transition(swap) }
                else if hover.expanded { controls.transition(swap) }
                else { CapsuleGlass(radius: 5).frame(width: 64, height: 9).padding(.vertical, 10).opacity(hover.dimmed ? 0.1 : 1).transition(.opacity) }
            }
        }
        .capsuleRegion(.surface)
    }

    private var tooltip: String? {
        switch hover.target {
        case .dictate: return "Dictate  \(model.shortcut.display)"
        case .notes: return notetaker.hasDraft ? "Open unsaved notes" : "Start notetaker  \(model.notesShortcut.display)"
        // The newest words of what was just said, so you can see it's listening.
        case .stop where model.active && !notetaker.isBusy: return model.phase == .finishing ? "Finishing…" : "Finish dictation"
        case .stop: return notetaker.lastLine.isEmpty ? "Stop and write notes" : notetaker.lastLine.count > 56 ? "…" + notetaker.lastLine.suffix(55) : notetaker.lastLine
        default: return nil
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            roundButton("mic.fill", target: .dictate, label: "Dictate") { model.toggle() }
            roundButton(notetaker.hasDraft ? "note.text" : "record.circle", target: .notes, label: notetaker.hasDraft ? "Open unsaved notes" : "Start notetaker") { model.toggleNotes() }
        }
    }

    private func roundButton(_ symbol: String, target: CapsuleHover.Target, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                .frame(width: 46, height: 32)
                .background(.white.opacity(hover.target == target ? 0.12 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background { CapsuleGlass(radius: 16) }
        .capsuleRegion(target)
        .accessibilityLabel(label)
    }

    private func recordingPill(_ since: Date) -> some View {
        HStack(spacing: 9) {
            PulsingDot(color: .red, size: 8)
            TimelineView(.periodic(from: since, by: 1)) { context in
                Text(Self.clock(context.date.timeIntervalSince(since))).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(.white)
            }
            Button { Task { await notetaker.stop() } } label: {
                Image(systemName: "stop.fill").font(.system(size: 9)).foregroundStyle(.black)
                    .frame(width: 20, height: 20).background(.white, in: Circle()).contentShape(Circle())
            }
            .buttonStyle(.plain).capsuleRegion(.stop).accessibilityLabel("Stop notetaker and write notes")
        }
        .padding(.leading, 13).padding(.trailing, 6).frame(height: 32)
        .background { CapsuleGlass(radius: 16) }
    }

    /// While dictating: a live level, the elapsed time, and a stop button, like the notetaker's pill.
    private var dictationPill: some View {
        HStack(spacing: 9) {
            Image(systemName: "waveform").font(.system(size: 12, weight: .semibold)).foregroundStyle(WispStyle.accent)
                .symbolEffect(.variableColor.iterative, isActive: model.phase == .listening && !reduceMotion)
            if let since = model.startedAt {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text(Self.clock(context.date.timeIntervalSince(since))).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(.white)
                }
            } else {
                Text(model.phase == .preparing ? "Starting…" : "Finishing…").font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
            }
            Button { model.finish() } label: {
                Image(systemName: "stop.fill").font(.system(size: 9)).foregroundStyle(.black)
                    .frame(width: 20, height: 20).background(.white, in: Circle()).contentShape(Circle())
            }
            .buttonStyle(.plain).capsuleRegion(.stop).accessibilityLabel("Finish dictation")
            .disabled(model.phase == .finishing)
        }
        .padding(.leading, 13).padding(.trailing, 6).frame(height: 32)
        .background { CapsuleGlass(radius: 16) }
    }

    private func statusPill(_ text: String, spinner: Bool) -> some View {
        HStack(spacing: 8) {
            if spinner { ProgressView().controlSize(.small).tint(.white) }
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
        }
        .padding(.horizontal, 14).frame(height: 32)
        .background { CapsuleGlass(radius: 16) }
    }

    private func failedCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).font(.system(size: 13))
            Text(message).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            Button { notetaker.dismiss() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.7)).frame(width: 20, height: 20) }
                .buttonStyle(.plain).accessibilityLabel("Dismiss")
        }
        .padding(12).frame(width: 320, alignment: .leading)
        .background { CapsuleGlass(radius: 16) }
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Dark Liquid Glass with a hairline, matching the notch's black.
struct CapsuleGlass: View {
    var radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if reduceTransparency { shape.fill(Color(white: 0.1)) }
            else { Color.clear.glassEffect(.regular.tint(.black.opacity(0.45)), in: shape) }
        }
        // Hairlines at half a point stay crisp on Retina: light inside for dark backgrounds, dark outside for light ones.
        .overlay { shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }
        .overlay { shape.stroke(.black.opacity(0.12), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .allowsHitTesting(false)
    }
}

private final class CapsulePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class CapsuleHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the launcher window: bottom center of the screen you're on, above the Dock, clicks passing through except on controls.
@MainActor final class CapsuleController {

    private let panel = CapsulePanel(contentRect: NSRect(origin: .zero, size: CapsuleView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let hover = CapsuleHover()
    private let notetaker: Notetaker
    private let model: Model
    private var subscriptions = Set<AnyCancellable>()
    private var screen: NSScreen?

    init(model: Model, notetaker: Notetaker) {
        self.notetaker = notetaker
        self.model = model
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.contentView = CapsuleHostingView(rootView: CapsuleView(hover: hover, notetaker: notetaker, model: model))
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in MainActor.assumeIsolated { self?.track() } }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in self?.track(); return event }
        notetaker.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.update() } }.store(in: &subscriptions)
        model.$phase.sink { [weak self] _ in DispatchQueue.main.async { self?.update() } }.store(in: &subscriptions)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screen = nil; self?.update() }
        }
        update()
    }

    func update() {
        guard notetaker.showLauncher || notetaker.state != .idle else { panel.orderOut(nil); hover.collapse(); return }
        place()
        if !panel.isVisible { hover.wake(); panel.orderFrontRegardless() }
        track()
    }

    /// Follows the pointer to another display, but never while the launcher is open or the notetaker is showing something.
    private func place() {
        let pointer = NSEvent.mouseLocation
        let current = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        guard let current, screen == nil || (current != screen && !hover.expanded && notetaker.state == .idle) else { return }
        screen = current
        let frame = current.visibleFrame
        panel.setFrameOrigin(NSPoint(x: frame.midX - CapsuleView.size.width / 2, y: frame.minY + 2))
    }

    private func track() {
        guard panel.isVisible else { return }
        let pointer = NSEvent.mouseLocation
        if let screen, !NSMouseInRect(pointer, screen.frame, false) { place() }
        let frame = panel.frame
        let point = CGPoint(x: pointer.x - frame.minX, y: frame.maxY - pointer.y)
        // Controls only open from rest; while the notetaker shows something, hovering just reveals hints.
        hover.move(to: frame.insetBy(dx: -20, dy: -20).contains(pointer) ? point : nil)
        let busy = notetaker.isBusy || model.active || { if case .failed = notetaker.state { return true }; return false }()
        let interactive = busy ? (hover.regions[.surface]?.insetBy(dx: -4, dy: -4).contains(point) ?? false) : hover.interactive(point)
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }
}
