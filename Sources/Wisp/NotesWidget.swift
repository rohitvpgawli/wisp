import SwiftUI
import AppKit
import Combine
import WispCore

/// Wisp Notes' preview on the right edge of the screen. It opens in full when a meeting starts (live transcript and level
/// meters), shows the notes as Apple Intelligence writes them, then becomes an editable draft with Copy and Save to Notes.
/// Collapsed, it's a glass notes icon. Drag it anywhere by its header or icon; the position is remembered.
struct NotesWidgetView: View {
    static let iconSize: CGFloat = 48
    static let panelSize = CGSize(width: 392, height: 560)
    static let panelRadius: CGFloat = 24
    static let iconRadius: CGFloat = 16
    @ObservedObject var notetaker: Notetaker
    @ViewState private var confirmDiscard = false
    @ViewState private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if notetaker.expanded { panel } else { icon }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .tint(WispStyle.accent)
        .onChange(of: notetaker.state) { confirmDiscard = false }
        // Drop a voice memo or meeting recording to make notes from it (refused, with a notice, while notes are open).
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { MeetingImport.accepts($0.lastPathComponent) }) else { return false }
            notetaker.onImport?(url); return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: notetaker.expanded ? Self.panelRadius : Self.iconRadius, style: .continuous)
                    .strokeBorder(WispStyle.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5])).allowsHitTesting(false)
            }
        }
    }
    @ViewState private var dropTargeted = false

    // MARK: Icon

    private var icon: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "note.text").font(.system(size: 19, weight: .medium)).foregroundStyle(.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            badge.padding(7)
        }
        .contentShape(Rectangle())
        // A drag moves it; a click opens it.
        .gesture(WindowDragGesture())
        .onTapGesture { notetaker.expanded = true }
        .help(notetaker.isRecording ? "Wisp Notes is recording. Click to open, drag to move." : "Wisp Notes. Click to open, drag to move.")
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Show Wisp Notes")
    }

    @ViewBuilder private var badge: some View {
        switch notetaker.state {
        case .recording: PulsingDot(color: .red, size: 8)
        case .transcribing, .writing, .saving: ProgressView().controlSize(.mini)
        case .review: Circle().fill(WispStyle.accent).frame(width: 8, height: 8)
        default: EmptyView()
        }
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let notice = notetaker.notice { banner(notice, symbol: "info.circle.fill", color: WispStyle.accent) }
            if let problem = notetaker.problem { banner(problem, symbol: "exclamationmark.triangle.fill", color: .orange) }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: notetaker.notice)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: notetaker.problem)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 11) {
            VStack(alignment: .leading, spacing: 4) {
                if notetaker.draft != nil && notetaker.state == .review {
                    TextField("Title", text: Binding(get: { notetaker.draft?.title ?? "" }, set: { notetaker.draft?.title = $0 }), axis: .vertical)
                        .textFieldStyle(.plain).font(.system(size: 13.5, weight: .semibold)).lineLimit(1...2)
                } else {
                    Text(notetaker.draft?.title ?? "Wisp Notes").font(.system(size: 13.5, weight: .semibold)).lineLimit(2)
                }
                status
            }
            Spacer(minLength: 6)
            circleButton(copied ? "checkmark" : "doc.on.doc", help: "Copy notes") {
                notetaker.copyDraft(); copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            }
            .disabled(notetaker.lines.isEmpty && notetaker.draft == nil)
            circleButton("arrow.down.right.and.arrow.up.left", help: "Minimize") { notetaker.expanded = false }
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 14)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
        .overlay(alignment: .bottom) { Divider().opacity(0.5) }
    }

    @ViewBuilder private var status: some View {
        switch notetaker.state {
        case .starting(let message): caption(message)
        case .recording(let since):
            HStack(spacing: 8) {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    HStack(spacing: 5) {
                        PulsingDot(color: .red, size: 6)
                        Text(CapsuleView.clock(context.date.timeIntervalSince(since))).font(.system(size: 11, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(.red)
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(Color.red.opacity(0.12), in: Capsule())
                }
                LevelMeters(levels: notetaker.levels)
            }
        case .transcribing(let file, _): caption("Transcribing “\(file)” on this Mac")
        case .writing: caption(notetaker.importedFile.map { "Writing notes from “\($0)”…" } ?? "Writing notes on this Mac…")
        case .review:
            if let draft = notetaker.draft {
                caption("Unsaved · \(Notetaker.durationLabel(draft.duration))\(draft.audio.isEmpty ? "" : " · with audio")")
            }
        case .saving: caption(notetaker.destination == .wisp ? "Saving…" : "Saving to Notes…")
        case .saved: caption(notetaker.savedTo == .wisp ? "Saved in Wisp" : "Saved to Notes")
        case .failed(let message): caption(message)
        case .idle: EmptyView()
        }
    }

    private func caption(_ text: String) -> some View { Text(text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2) }

    private func banner(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11.5))
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 14).padding(.top, 10)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder private var content: some View {
        switch notetaker.state {
        case .review, .saving:
            VStack(alignment: .leading, spacing: 0) {
                TextEditor(text: Binding(get: { notetaker.draft?.document ?? "" }, set: { notetaker.draft?.document = $0 }))
                    .font(.system(size: 13)).lineSpacing(4).scrollContentBackground(.hidden)
                    .padding(.horizontal, 13).padding(.top, 10)
                    .disabled(notetaker.state == .saving)
                Text("Everything here is editable. Fix names or misheard words, then save.")
                    .font(.system(size: 10.5)).foregroundStyle(.tertiary).padding(.horizontal, 18).padding(.bottom, 8)
            }
        case .saved:
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 40, weight: .light)).foregroundStyle(.green)
                Text(notetaker.savedTo == .wisp ? "Saved in Wisp" : "Saved to Notes").font(.system(size: 15, weight: .semibold))
                Text(notetaker.savedTo == .wisp ? "With the recording, in the Notes tab." : "In your “\(notetaker.notesFolder)” folder.").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 30, weight: .light)).foregroundStyle(.orange)
                Text(message).font(.system(size: 12.5)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            VStack(alignment: .leading, spacing: 0) {
                if notetaker.isRecording { catchUp }
                liveView
            }
        }
    }

    /// "Catch me up": a few points on the last few minutes, above the live transcript. The points box scrolls past 120 points tall.
    private var catchUp: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let points = notetaker.catchUpPoints {
                HStack(alignment: .top, spacing: 8) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("•")
                                    Text(point).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .font(.system(size: 12)).lineSpacing(2).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: 120)
                    Button { notetaker.dismissCatchUp() } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 20, height: 20).contentShape(Circle())
                    }
                    .buttonStyle(.plain).help("Hide").accessibilityLabel("Hide catch-up")
                }
                .padding(11)
                .background(WispStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(WispStyle.accent.opacity(0.25), lineWidth: 0.5))
            }
            HStack(spacing: 8) {
                if notetaker.catchingUp {
                    ProgressView().controlSize(.small)
                    Text("Catching up…").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button { Task { await notetaker.catchUp() } } label: { Label("Catch me up", systemImage: "sparkles").font(.system(size: 11)) }
                    .buttonStyle(GhostButtonStyle()).disabled(notetaker.catchingUp)
            }
        }
        .padding(.horizontal, 18).padding(.top, 10)
    }

    /// The conversation as it's spoken, with notes appearing above it once the meeting ends.
    private var liveView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !notetaker.writing.isEmpty { writingCard }
                    let lines = MeetingNotes.merge(notetaker.lines)
                    if lines.isEmpty && notetaker.live.values.allSatisfy(\.isEmpty) && notetaker.writing.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "waveform").font(.system(size: 26, weight: .light)).foregroundStyle(WispStyle.accent)
                                .symbolEffect(.variableColor.iterative, isActive: notetaker.isRecording && !reduceMotion)
                            Text(notetaker.isRecording ? "Listening. Words appear here as people speak." :
                                    notetaker.importedFile != nil ? "Reading the recording. Words appear here as they’re transcribed." : "Getting ready…")
                                .multilineTextAlignment(.center)
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity).padding(.top, 70)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        // One recording can't tell voices apart: imported lines show only their time.
                        if notetaker.importedFile != nil { recorded(line.text, at: line.start) } else { turn(line.speaker, line.text, at: line.start, live: false) }
                    }
                    ForEach([MeetingNotes.Speaker.me, .them], id: \.self) { speaker in
                        let text = notetaker.liveText(speaker)
                        if !text.isEmpty { turn(speaker, text, at: nil, live: true) }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(18)
            }
            .onChange(of: notetaker.lines.count) { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: notetaker.live) { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private var writingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Apple Intelligence", systemImage: "sparkles").font(.system(size: 10, weight: .semibold)).foregroundStyle(WispStyle.accent)
                .symbolEffect(.pulse, isActive: notetaker.state == .writing && !reduceMotion)
            Text(notetaker.writing).font(.system(size: 12.5)).lineSpacing(3).textSelection(.enabled)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(WispStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(WispStyle.accent.opacity(0.25), lineWidth: 0.5))
    }

    private func recorded(_ text: String, at start: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(CapsuleView.clock(start)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.tertiary)
            Text(text).font(.system(size: 13)).lineSpacing(3).textSelection(.enabled)
        }
    }

    private func turn(_ speaker: MeetingNotes.Speaker, _ text: String, at start: Double?, live: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: speaker == .me ? "person.fill" : "person.2.fill").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(speaker == .me ? Color.white : Color.primary.opacity(0.7))
                .frame(width: 22, height: 22)
                .background(speaker == .me ? AnyShapeStyle(WispStyle.accent) : AnyShapeStyle(Color.primary.opacity(0.1)), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(speaker.rawValue).font(.system(size: 11, weight: .semibold))
                    if let start { Text(CapsuleView.clock(start)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.tertiary) }
                }
                Text(text).font(.system(size: 13)).lineSpacing(3).foregroundStyle(live ? .secondary : .primary).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        Group {
            switch notetaker.state {
            case .starting:
                HStack { Spacer(); Button("Cancel") { notetaker.cancel() }.buttonStyle(GhostButtonStyle()) }
            case .recording:
                HStack(spacing: 10) {
                    Label(notetaker.keepRecording ? "Audio kept for this note" : "Audio not kept", systemImage: notetaker.keepRecording ? "waveform.circle" : "waveform.slash")
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Spacer()
                    Button { Task { await notetaker.stop() } } label: { Label("Stop", systemImage: "stop.fill") }.buttonStyle(PillButtonStyle(color: .red))
                }
            case .transcribing(_, let percent):
                HStack(spacing: 10) {
                    ProgressView(value: Double(percent), total: 100).progressViewStyle(.linear).frame(maxWidth: 170)
                    Text("\(percent)%").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { notetaker.cancel() }.buttonStyle(GhostButtonStyle())
                }
                .accessibilityElement(children: .combine).accessibilityLabel("Transcribing, \(percent) percent")
            case .writing:
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("This takes a few seconds.").font(.system(size: 11)).foregroundStyle(.secondary); Spacer() }
            case .review, .saving:
                HStack(spacing: 8) {
                    Button(confirmDiscard ? "Discard notes and audio?" : "Discard") {
                        if confirmDiscard { notetaker.discard() } else { confirmDiscard = true }
                    }
                    .buttonStyle(GhostButtonStyle(destructive: confirmDiscard))
                    Spacer()
                    if notetaker.state == .saving { ProgressView().controlSize(.small) }
                    Button { Task { await notetaker.save() } } label: { Label(notetaker.destination == .wisp ? "Save" : "Save to Notes", systemImage: "square.and.arrow.down.fill") }
                        .buttonStyle(PillButtonStyle()).disabled(notetaker.state == .saving)
                }
            case .saved:
                HStack { Spacer(); Button(notetaker.savedTo == .wisp ? "Open note" : "Open in Notes") { notetaker.openSaved() }.buttonStyle(PillButtonStyle()) }
            default:
                HStack { Spacer(); Button("Close") { notetaker.dismiss(); notetaker.expanded = false }.buttonStyle(GhostButtonStyle()) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .overlay(alignment: .top) { Divider().opacity(0.5) }
    }

    private func circleButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(width: 28, height: 28)
                .background(Color.primary.opacity(0.06), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

/// Two small live meters, so it's clear both sides are being heard.
private struct LevelMeters: View {
    @ObservedObject var levels: MeetingLevels
    var body: some View {
        HStack(spacing: 8) {
            meter("You", levels.values[.me] ?? 0, WispStyle.accent)
            meter("Others", levels.values[.them] ?? 0, Color.secondary)
        }
    }
    private func meter(_ label: String, _ level: Double, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
            HStack(alignment: .center, spacing: 1.5) {
                ForEach(0..<5) { i in
                    Capsule().fill(level > Double(i) / 5 + 0.04 ? color : Color.primary.opacity(0.12))
                        .frame(width: 2.5, height: 4 + CGFloat(i) * 1.6)
                }
            }
            .animation(.easeOut(duration: 0.1), value: level)
        }
        .accessibilityElement().accessibilityLabel("\(label) level")
    }
}

struct PulsingDot: View {
    var color: Color
    var size: CGFloat
    @ViewState private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Circle().fill(color).frame(width: size, height: size).opacity(dim ? 0.4 : 1)
            .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { dim = true } } }
            .accessibilityLabel("Recording")
    }
}

/// The primary action: a filled capsule with a soft top highlight.
struct PillButtonStyle: ButtonStyle {
    var color: Color = WispStyle.accent
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 15).frame(height: 30)
            .background {
                Capsule().fill(color.gradient)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                    .shadow(color: color.opacity(0.35), radius: configuration.isPressed ? 2 : 6, y: configuration.isPressed ? 1 : 3)
            }
            .opacity(enabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    var destructive = false
    /// On a dark gradient (the Home page's Wisp Notes card).
    var onDark = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium)).foregroundStyle(destructive ? Color.red : onDark ? Color.white : Color.secondary)
            .padding(.horizontal, 11).frame(height: 30)
            .background((onDark ? Color.white : Color.primary).opacity(configuration.isPressed ? 0.2 : onDark ? 0.14 : 0.05), in: Capsule())
    }
}

/// Takes typing (title and notes) without activating Wisp, so the meeting app keeps focus until you click in.
final class NotesPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class NotesHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A clear window lets clicks through any fully transparent pixel, and glass between lines of text can be exactly that.
/// A barely-there fill over the rounded shape makes every point of the widget take the click.
final class HitView: NSView {
    var radius: CGFloat = 0 { didSet { layer?.cornerRadius = radius } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // 0.01 survives 8-bit alpha (≈3/255); anything that rounds to 0 lets clicks through again.
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
}

/// Places the widget (top-right by default, or wherever it was dragged), sizes it to the icon or the panel, and gives it
/// native Liquid Glass with a real window shadow, which keeps the edges clean on any background.
@MainActor final class NotesWidgetController {
    private let panel = NotesPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let glass = NSGlassEffectView()
    private let hit = HitView(frame: .zero)
    private let notetaker: Notetaker
    private var subscriptions = Set<AnyCancellable>()
    private var screen: NSScreen?
    private var placing = false
    private static let margin: CGFloat = 16
    private static let offsetKey = "notesWidgetOffset"

    init(notetaker: Notetaker) {
        self.notetaker = notetaker
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = true
        glass.style = .regular
        let host = NotesHostingView(rootView: NotesWidgetView(notetaker: notetaker))
        // The controller alone sizes the window. Left to SwiftUI, a growing transcript or long draft stretches it off the screen.
        host.sizingOptions = []
        glass.contentView = host
        glass.autoresizingMask = [.width, .height]
        hit.addSubview(glass)
        panel.contentView = hit
        notetaker.$state.combineLatest(notetaker.$expanded).sink { [weak self] state, expanded in
            DispatchQueue.main.async { self?.update(state: state, expanded: expanded) }
        }.store(in: &subscriptions)
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.remember() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; self.screen = nil; self.update(state: notetaker.state, expanded: notetaker.expanded) }
        }
    }

    private func update(state: Notetaker.State, expanded: Bool) {
        let visible: Bool
        switch state {
        case .idle: visible = false
        case .failed: visible = expanded
        default: visible = true
        }
        guard visible else { panel.orderOut(nil); screen = nil; return }
        if screen == nil { screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main }
        guard let area = screen?.visibleFrame else { return }
        let size = expanded ? NotesWidgetView.panelSize : CGSize(width: NotesWidgetView.iconSize, height: NotesWidgetView.iconSize)
        // The top-right corner is the anchor, so the icon and the open panel sit in the same place.
        let offset = Self.savedOffset ?? CGSize(width: Self.margin, height: max(Self.margin, (area.height - NotesWidgetView.panelSize.height) / 2))
        var frame = NSRect(x: area.maxX - offset.width - size.width, y: area.maxY - offset.height - size.height, width: size.width, height: size.height)
        frame.origin.x = min(max(frame.minX, area.minX + 4), area.maxX - size.width - 4)
        frame.origin.y = min(max(frame.minY, area.minY + 4), area.maxY - size.height - 4)
        let radius = expanded ? NotesWidgetView.panelRadius : NotesWidgetView.iconRadius
        glass.cornerRadius = radius; hit.radius = radius
        if panel.frame != frame {
            placing = true
            panel.setFrame(frame, display: true)
            glass.frame = hit.bounds
            placing = false
            panel.invalidateShadow()
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if !expanded, panel.isKeyWindow { panel.resignKey() }
    }

    /// Saves where the person dragged it, as a distance from the screen's top-right corner.
    private func remember() {
        guard !placing, let area = (panel.screen ?? screen)?.visibleFrame else { return }
        screen = panel.screen ?? screen
        let offset = CGSize(width: area.maxX - panel.frame.maxX, height: area.maxY - panel.frame.maxY)
        UserDefaults.standard.set([offset.width, offset.height], forKey: Self.offsetKey)
    }

    private static var savedOffset: CGSize? {
        guard let values = UserDefaults.standard.array(forKey: offsetKey) as? [Double], values.count == 2 else { return nil }
        return CGSize(width: values[0], height: values[1])
    }
}
