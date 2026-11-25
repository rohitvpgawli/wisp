import SwiftUI
import AppKit
import WispCore

/// Bars that move with the voice. Each bar breathes on its own phase so the wave never looks frozen.
struct VoiceWave: View {
    var level: Double
    var color: Color = Color(red: 0.91, green: 0.32, blue: 0.52)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let shape: [Double] = [0.35, 0.55, 0.8, 1, 0.75, 0.9, 0.6, 0.4]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || level < 0.02)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(shape.indices, id: \.self) { index in
                    let wobble = reduceMotion ? 1 : 0.65 + 0.35 * sin(time * 9 + Double(index) * 1.7)
                    Capsule().fill(color.opacity(0.55 + shape[index] * 0.45))
                        .frame(width: 3, height: max(3, 3 + 17 * level * shape[index] * wobble))
                }
            }
        }
        .frame(width: 44, height: 22)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: level)
        .accessibilityLabel("Microphone level")
    }
}

private struct NotchGlow: View {
    let outline: UnevenRoundedRectangle
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let colors: [Color] = [
        Color(red: 0.36, green: 0.53, blue: 1),
        Color(red: 0.53, green: 0.76, blue: 1),
        WispStyle.accent,
        Color(red: 0.79, green: 0.56, blue: 1),
        Color(red: 0.36, green: 0.53, blue: 1)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { frame in
            let time = reduceMotion ? 0 : frame.date.timeIntervalSinceReferenceDate
            let turn = time.truncatingRemainder(dividingBy: 5.2) / 5.2
            let travel = turn + 0.03 * sin(turn * 2 * .pi)
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                let edge = outline.path(in: bounds.insetBy(dx: 1, dy: 1))
                let gradient = GraphicsContext.Shading.conicGradient(Gradient(colors: Self.colors),
                    center: CGPoint(x: bounds.midX, y: bounds.midY), angle: .degrees(turn * 360))
                context.clip(to: outline.path(in: bounds))
                context.drawLayer { rim in
                    rim.opacity = 0.52
                    rim.addFilter(.blur(radius: 5))
                    rim.stroke(edge, with: gradient, lineWidth: 5)
                }

                // Follow the perimeter itself so the light travels through the corners and along the sides.
                let leading = Self.arc(on: edge, start: travel, length: 0.17 + 0.06 * level)
                let trailing = Self.arc(on: edge, start: (travel + 0.49).truncatingRemainder(dividingBy: 1), length: 0.13)
                context.drawLayer { bloom in
                    bloom.addFilter(.blur(radius: 8))
                    bloom.stroke(leading, with: gradient, style: StrokeStyle(lineWidth: 15, lineCap: .round))
                    bloom.stroke(trailing, with: gradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                }
                context.drawLayer { highlights in
                    highlights.addFilter(.blur(radius: 2.5))
                    highlights.stroke(leading, with: gradient, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    highlights.stroke(trailing, with: gradient, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }
        }
        .opacity(0.12 + 0.88 * level)
        .animation(reduceMotion ? nil : .easeOut(duration: level > 0 ? 0.12 : 0.36), value: level)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func arc(on edge: Path, start: Double, length: Double) -> Path {
        let end = start + length
        var arc = edge.trimmedPath(from: start, to: min(1, end))
        if end > 1 { arc.addPath(edge.trimmedPath(from: 0, to: end - 1)) }
        return arc
    }
}

struct NotchHeader: View {
    let phase: Model.Phase
    let level: Double
    let startedAt: Date?
    var preview = false
    let cameraWidth: CGFloat
    let height: CGFloat
    /// Shown on the resting pill so the next step is obvious.
    var shortcut = ""
    /// Briefly true after a sentence lands during a hands-free session.
    var inserted = false
    /// Briefly true after "scratch that" removed the last sentence.
    var removed = false
    var expand: () -> Void = {}
    var stop: () -> Void = {}
    /// Opening the microphone takes a moment; it looks exactly like listening so nothing flashes.
    private var listening: Bool { phase == .listening || phase == .preparing }
    var body: some View {
        HStack(spacing: 0) {
            Button(action: expand) {
                HStack(spacing: 6) {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                        .contentTransition(.symbolEffect(.replace))
                    Group {
                        if phase == .ready { EmptyView() }
                        else if removed && phase == .listening { Text("Removed") }
                        else if inserted && phase == .listening { Text("Inserted") }
                        else if listening {
                            if preview { Text("0:12") } else if let startedAt { Text(startedAt, style: .timer) } else { Text("0:00") }
                        } else { Text(label).lineLimit(1) }
                    }.monospacedDigit().transition(.opacity)
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.72))
                    .frame(maxWidth: .infinity, minHeight: height)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).help(phase == .ready ? "Start dictation" : "Show dictation details")
                .accessibilityLabel(phase == .ready ? "Wisp is ready. Start dictation" : "\(phase.rawValue). Show details")
            // At rest the notch itself starts dictation too: with the wings tucked away it's the only part left to click.
            Color.clear.frame(width: cameraWidth, height: height).contentShape(Rectangle())
                .onTapGesture { if phase == .ready { expand() } }.accessibilityHidden(true)
            Button(action: stop) {
                Group {
                    if listening { VoiceWave(level: level, color: Color(red: 0.70, green: 0.64, blue: 1)) }
                    else if phase == .finishing { ProgressView().controlSize(.mini).tint(.white.opacity(0.6)) }
                    // Pinned to the header's height: a bare Color.clear takes all the height offered and stretched the notch.
                    else if phase == .delivered { Color.clear.frame(height: height) }
                    else if phase == .ready && !shortcut.isEmpty { Text(shortcut).font(.system(size: 10.5, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.42)) }
                    else { Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.6)) }
                }.transition(.opacity).frame(maxWidth: .infinity, minHeight: height).contentShape(Rectangle())
            }.buttonStyle(.plain).help(phase == .listening ? "Finish now" : phase == .ready ? "Start dictation" : "Show details")
                .accessibilityLabel(phase == .listening ? "Finish dictation" : phase == .ready ? "Start dictation" : "Show details")
        }
        // Header content cross-fades between states instead of swapping.
        .animation(.easeInOut(duration: 0.22), value: phase)
        .animation(.easeInOut(duration: 0.22), value: inserted)
        .animation(.easeInOut(duration: 0.22), value: removed)
    }
    var tint: Color {
        switch phase {
        case .recovery: return .orange
        case .listening where removed: return .white.opacity(0.8)
        case .listening where inserted: return Color(red: 0.54, green: 0.86, blue: 0.66)
        case .listening, .preparing: return Color(red: 0.70, green: 0.64, blue: 1)
        default: return Color(red: 0.54, green: 0.86, blue: 0.66)
        }
    }
    var icon: String {
        if removed && phase == .listening { return "arrow.uturn.backward.circle.fill" }
        if inserted && phase == .listening { return "checkmark.circle.fill" }
        switch phase { case .delivered: return "checkmark.circle.fill"; case .recovery: return "exclamationmark.circle.fill"; case .listening, .preparing: return "mic.fill"; default: return "waveform" }
    }
    var label: String {
        switch phase { case .ready: return "Ready"; case .preparing: return "Starting"; case .finishing: return "Finishing"; case .delivered: return "Inserted"; case .review: return "Review"; case .recovery: return "Saved"; case .listening: return "Listening" }
    }
}

/// The notch while Wisp Notes records: a red waveform, live with the meeting's voices. No text, no timer, no buttons;
/// the notes widget has the transcript and the controls.
struct NotesNotchHeader: View {
    @ObservedObject var levels: MeetingLevels
    let cameraWidth: CGFloat
    let height: CGFloat
    private let red = Color(red: 1, green: 0.38, blue: 0.45)
    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "waveform").font(.system(size: 11, weight: .semibold)).foregroundStyle(red)
                .frame(maxWidth: .infinity, minHeight: height)
            Color.clear.frame(width: cameraWidth, height: height)
            VoiceWave(level: max(levels.values[.me] ?? 0, levels.values[.them] ?? 0), color: red).scaleEffect(0.8)
                .frame(maxWidth: .infinity, minHeight: height)
        }
        .accessibilityElement().accessibilityLabel("Wisp Notes is recording")
    }
}

struct HUDView: View {
    // Layout metrics shared by the view and the window sizing so both always agree.
    static let inset: CGFloat = 22
    static let textSize: CGFloat = 15
    static let lineSpacing: CGFloat = 3
    static let messageSize: CGFloat = 10.5
    static let footerHeight: CGFloat = 14
    /// Live text grows to this many lines, then scrolls so the notch stays compact.
    static let liveLines = 2
    static let buttonRowHeight: CGFloat = 30
    /// Height of `text` wrapped to `width`, capped at `maxLines`.
    static func textHeight(_ text: String, width: CGFloat, size: CGFloat, maxLines: Int) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size)
        let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = lineSpacing
        let bounds = ((text.isEmpty ? " " : text) as NSString).boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font, .paragraphStyle: paragraph])
        let line = ceil(font.ascender - font.descender + font.leading)
        let cap = line * CGFloat(maxLines) + lineSpacing * CGFloat(maxLines - 1)
        return min(ceil(bounds.height), cap) + 1
    }
    /// The tallest the lower panel can get; the window is sized for this once and never resizes while shown.
    static func maxBodyHeight(width: CGFloat) -> CGFloat {
        func block(_ lines: Int, _ size: CGFloat) -> CGFloat {
            let font = NSFont.systemFont(ofSize: size)
            return ceil(font.ascender - font.descender + font.leading) * CGFloat(lines) + lineSpacing * CGFloat(lines - 1) + 1
        }
        let live = 4 + block(liveLines, textSize) + 10 + footerHeight + 14
        let actions = 4 + 24 + 10 + block(4, textSize) + 10 + block(2, messageSize) + 14 + buttonRowHeight + 16
        return ceil(max(live, actions))
    }
    /// How many lines a block of live text occupies, used to animate each new line into place.
    static func lineCount(_ height: CGFloat) -> Int {
        let font = NSFont.systemFont(ofSize: textSize)
        return Int(((height + lineSpacing) / (ceil(font.ascender - font.descender + font.leading) + lineSpacing)).rounded())
    }
    /// Height of the lower panel for the model's current state.
    @MainActor static func bodyHeight(for model: Model, width: CGFloat) -> CGFloat {
        guard model.showsBody else { return 0 }
        let textWidth = width - inset * 2
        if isLive(model) {
            return 4 + textHeight(liveString(model), width: textWidth, size: textSize, maxLines: liveLines) + 10 + footerHeight + 14
        }
        let text = textHeight(displayText(model), width: textWidth, size: textSize, maxLines: 4)
        let message = visibleMessage(model).isEmpty ? 0 : 10 + textHeight(visibleMessage(model), width: textWidth, size: messageSize, maxLines: 2)
        // top inset, close row, spacing, text, message, spacing, buttons, bottom inset
        return 4 + 24 + 10 + text + message + 14 + buttonRowHeight + 16
    }
    @MainActor static func displayText(_ model: Model) -> String {
        model.transcript.isEmpty ? (model.phase == .recovery ? "Couldn’t start dictation." : "Go ahead. We’re listening.") : model.transcript
    }
    @MainActor static func visibleMessage(_ model: Model) -> String { model.isPreview ? "" : model.message }
    /// Between sessions the notch rests as a slim pill hugging the camera; everything else uses the full width.
    @MainActor static func isCompact(_ model: Model) -> Bool { model.phase == .ready && !model.showsBody }
    /// Each side of the idle pill: room for the Wisp mark on one side and the shortcut on the other.
    static func compactWing(_ shortcut: String) -> CGFloat {
        let width = (shortcut as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10.5, weight: .medium)]).width
        return max(42, ceil(width) + 24)
    }
    /// Without a camera housing, the idle pill closes up instead of leaving an empty gap.
    static func gap(camera: CGFloat, attached: Bool, compact: Bool) -> CGFloat { attached || !compact ? camera : 6 }
    @MainActor static func layoutWidth(for model: Model, full: CGFloat, camera: CGFloat, attached: Bool) -> CGFloat {
        guard isCompact(model) else { return full }
        // Tucked, the pill is only the camera housing: nothing drawn on the menu bar, nothing taking its clicks.
        if model.tucked && attached { return camera }
        return compactWidth(model, camera: camera, attached: attached)
    }
    /// The resting pill with its wings out.
    @MainActor static func compactWidth(_ model: Model, camera: CGFloat, attached: Bool) -> CGFloat {
        gap(camera: camera, attached: attached, compact: true) + 2 * compactWing(Hotkeys.pushToTalkKey)
    }
    @MainActor static func isLive(_ model: Model) -> Bool {
        ([.listening, .finishing].contains(model.phase) || model.phase == .delivered && (model.receipt != nil || !model.message.isEmpty)) && !model.expanded
    }
    /// The words the live area shows: what's being said, or the receipt of what cleanup removed.
    @MainActor static func liveString(_ model: Model) -> String {
        if model.transcript.isEmpty, let receipt = model.receipt { return Receipt.plain(receipt) }
        return model.transcript
    }
    @ObservedObject var model: Model
    var width: CGFloat
    var headerHeight: CGFloat
    var cameraWidth: CGFloat
    var attached: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let compact = Self.isCompact(model)
        let shape = Self.layoutWidth(for: model, full: width, camera: cameraWidth, attached: attached)
        let outline = UnevenRoundedRectangle(topLeadingRadius: attached ? 0 : 18, bottomLeadingRadius: model.showsBody ? 22 : 14,
                                             bottomTrailingRadius: model.showsBody ? 22 : 14, topTrailingRadius: attached ? 0 : 18,
                                             style: .continuous)
        VStack(spacing: 0) {
            Group {
                if model.notesActive && model.phase == .ready {
                    NotesNotchHeader(levels: model.notetaker.levels, cameraWidth: Self.gap(camera: cameraWidth, attached: attached, compact: compact), height: headerHeight)
                } else {
                    NotchHeader(phase: model.phase, level: model.audioLevel, startedAt: model.startedAt, preview: model.isPreview,
                                cameraWidth: Self.gap(camera: cameraWidth, attached: attached, compact: compact), height: headerHeight,
                                shortcut: Hotkeys.pushToTalkKey, inserted: model.justInserted, removed: model.justRemoved, expand: {
                        if model.phase == .ready { model.begin() } else { model.expanded.toggle() }
                    }, stop: {
                        if model.phase == .listening { model.finish() } else if model.phase == .ready { model.begin() } else { model.expanded.toggle() }
                    })
                }
            }
            // At rest the header keeps its wings-out width, so tucking crops the wings behind the camera instead of squeezing them.
            .frame(width: compact ? Self.compactWidth(model, camera: cameraWidth, attached: attached) : nil)
            if model.showsBody {
                Group {
                    if Self.isLive(model) { live } else { actions }
                }
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: -10)), removal: .opacity))
            }
        }
        .frame(width: shape)
        .clipped()
        .background {
            outline.fill(.black)
            if model.phase == .listening {
                NotchGlow(outline: outline, level: model.voiceGlowLevel)
            }
        }
        // One continuous shape: the pill springs wide when a session starts and settles back when it ends.
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.86), value: shape)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.84), value: model.showsBody)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.84), value: Self.isLive(model))
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.9), value: Self.bodyHeight(for: model, width: width))
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Live transcript

    var live: some View {
        VStack(alignment: .leading, spacing: 10) {
            let textWidth = width - Self.inset * 2
            let full = Self.textHeight(Self.liveString(model), width: textWidth, size: Self.textSize, maxLines: 99)
            let height = Self.textHeight(Self.liveString(model), width: textWidth, size: Self.textSize, maxLines: Self.liveLines)
            let overflowing = full > height
            // Grows to two lines, then the whole block slides up a line at a time as new lines wrap in.
            GlidingText(text: liveText.font(.system(size: Self.textSize)).lineSpacing(Self.lineSpacing),
                        width: textWidth, visible: height, full: full, animate: !reduceMotion)
                .mask(LinearGradient(stops: [.init(color: overflowing ? .clear : .black, location: 0), .init(color: .black, location: overflowing ? 0.42 : 0)], startPoint: .top, endPoint: .bottom))
            .accessibilityLabel(model.transcript)
            HStack(spacing: 7) {
                if model.phase == .listening && !model.held {
                    PauseRing(progress: model.pauseProgress).opacity(model.pauseProgress > 0 ? 1 : 0.35)
                }
                Text(status).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                    .contentTransition(.opacity).lineLimit(1)
                Spacer(minLength: 8)
                Label(model.targetName, systemImage: "arrow.turn.down.right").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.38)).lineLimit(1)
            }.frame(height: Self.footerHeight)
        }
        .padding(.horizontal, Self.inset).padding(.top, 4).padding(.bottom, 14)
        .frame(height: Self.bodyHeight(for: model, width: width), alignment: .top)
    }
    /// Live words in white, the still-changing tail dimmed, and fillers crossed out as they're heard.
    /// Between sentences it shows the receipt: the inserted sentence with what cleanup removed crossed out.
    var liveText: Text {
        if model.transcript.isEmpty, let receipt = model.receipt {
            var text = AttributedString()
            for (index, mark) in receipt.enumerated() {
                var word = AttributedString((index > 0 ? " " : "") + mark.text)
                // Removed words stay visible but struck through; replacements glow in Wisp's purple.
                word.foregroundColor = mark.removed ? .white.opacity(0.38) : mark.added ? Color(red: 0.76, green: 0.69, blue: 1) : .white.opacity(0.85)
                if mark.removed { word.strikethroughStyle = .single }
                text += word
            }
            return Text(text)
        }
        if model.transcript.isEmpty { return Text("Listening…").foregroundStyle(.white.opacity(0.42)) }
        let full = model.transcript
        var text = AttributedString(full)
        let settledCount = full.count - model.volatileTail.count
        text.foregroundColor = .white
        if settledCount < full.count {
            text[text.index(text.startIndex, offsetByCharacters: settledCount)...].foregroundColor = .white.opacity(0.42)
        }
        for range in Fillers.ranges(in: full) {
            guard let lower = AttributedString.Index(range.lowerBound, within: text), let upper = AttributedString.Index(range.upperBound, within: text) else { continue }
            text[lower..<upper].strikethroughStyle = .single
            text[lower..<upper].foregroundColor = .white.opacity(0.32)
        }
        return Text(text)
    }
    var status: String {
        if model.phase == .delivered { return model.message.isEmpty ? "Inserted" : model.message }
        if let receipt = model.receipt, model.transcript.isEmpty {
            let fixes = Receipt.fixCount(receipt)
            return fixes == 1 ? "Cleaned up 1 thing" : "Cleaned up \(fixes) things"
        }
        if model.phase == .finishing { return model.isCommand ? "Rewriting…" : model.copyOnly ? "Copying…" : model.reviewFirst ? "Preparing review…" : "Inserting…" }
        if !model.message.isEmpty && !model.isPreview { return model.message }
        if model.held { return model.isCommand ? "Release when done" : "Release Fn to insert" }
        if model.dictationMode == .continuous { return "\(Hotkeys.continuousLabel) to finish" }
        return "Pause to insert"
    }

    // MARK: Review and recovery

    var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.isPreview ? "NOTCH PREVIEW" : (model.isNotice ? "WISP" : model.phase == .recovery ? "LET’S KEEP YOUR WORDS" : model.targetName.uppercased()))
                    .font(.system(size: 9, weight: .semibold)).tracking(1.4).foregroundStyle(.white.opacity(0.45))
                Spacer()
                Button { model.cancel() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)).frame(width: 24, height: 24).background(.white.opacity(0.08), in: Circle()) }.buttonStyle(.plain).accessibilityLabel("Dismiss")
            }.frame(height: 24)
            ScrollView {
                Text(Self.displayText(model))
                    .font(.system(size: Self.textSize)).lineSpacing(Self.lineSpacing).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.automatic)
                .frame(height: Self.textHeight(Self.displayText(model), width: width - Self.inset * 2, size: Self.textSize, maxLines: 4))
            if !Self.visibleMessage(model).isEmpty {
                Text(Self.visibleMessage(model)).font(.system(size: Self.messageSize)).lineSpacing(Self.lineSpacing).foregroundStyle(.white.opacity(0.55))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            HStack {
                if model.isPreview {
                    Text("Microphone off").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                    Spacer(); Button("Done") { model.cancel() }.buttonStyle(NotchActionStyle())
                } else if model.phase == .listening {
                    Text("esc to cancel").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                    Spacer(); Button("Finish") { model.finish() }.buttonStyle(NotchActionStyle())
                } else {
                    if !model.transcript.isEmpty && !model.isNotice { Button(model.copied ? "Copied" : "Copy text") { model.copyTranscript() }.buttonStyle(.plain).font(.system(size: 11)) }
                    Spacer()
                    if model.phase == .review && model.isCommand { Button("Replace selection") { model.insert() }.buttonStyle(NotchActionStyle()) }
                    else if model.phase == .review && model.reviewFirst && !model.copyOnly { Button("Insert text") { model.insert() }.buttonStyle(NotchActionStyle()) }
                    else { Button("Dismiss") { model.cancel() }.buttonStyle(NotchActionStyle()) }
                }
            }.frame(height: Self.buttonRowHeight)
        }
        .padding(.horizontal, Self.inset).padding(.top, 4).padding(.bottom, 16)
        .frame(height: Self.bodyHeight(for: model, width: width), alignment: .top)
    }
}

/// Live text in a fixed window that shows the newest lines. Text changes land instantly (never cross-fading);
/// only the vertical position animates, so each new line slides the block up smoothly.
struct GlidingText<Content: View>: View {
    let text: Content
    let width: CGFloat
    let visible: CGFloat
    let full: CGFloat
    var animate = true
    /// Critically damped spring: settles without overshoot, so lines never bounce.
    static var response: Double { 0.42 }
    @ViewState private var from: CGFloat = 0
    @ViewState private var to: CGFloat = 0
    @ViewState private var start = Date.distantPast
    @ViewState private var ticking = false
    private var target: CGFloat { max(0, full - visible) }
    /// Position along the slide at `date`, following the spring curve 1 − (1 + ωt)·e^(−ωt).
    private func offset(at date: Date) -> CGFloat {
        let t = max(0, date.timeIntervalSince(start))
        let omega = 2 * Double.pi / Self.response
        let progress = 1 - (1 + omega * t) * exp(-omega * t)
        return from + (to - from) * CGFloat(min(1, progress))
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !ticking)) { context in
            text
                .frame(width: width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .transaction { $0.animation = nil }
                .offset(y: -offset(at: context.date))
        }
        .frame(width: width, height: visible, alignment: .topLeading)
        .clipped()
        .onAppear { from = target; to = target }
        .onChange(of: target) { old, new in
            // Slide up when a line wraps in; settle instantly when the recognizer revises text shorter.
            guard animate && new > old else { from = new; to = new; ticking = false; return }
            let now = Date()
            from = offset(at: now); to = new; start = now; ticking = true
            Task {
                try? await Task.sleep(for: .seconds(Self.response * 2))
                if Date().timeIntervalSince(start) >= Self.response * 2 - 0.01 { ticking = false }
            }
        }
    }
}

/// Fills as a pause approaches the auto-stop point, so stopping never feels arbitrary.
struct PauseRing: View {
    var progress: Double
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.16), lineWidth: 1.6)
            Circle().trim(from: 0, to: progress).stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.6, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: 11, height: 11)
        .animation(.linear(duration: 0.06), value: progress)
        .accessibilityHidden(true)
    }
}

struct NotchActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11, weight: .medium)).foregroundStyle(.black)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(.white.opacity(configuration.isPressed ? 0.75 : 0.95), in: Capsule())
    }
}

/// A screen-attached contour with gentle shoulders and a continuous lower edge.
struct NotchSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        let shoulder: CGFloat = 7
        let radius: CGFloat = min(19, rect.height / 2)
        return Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: rect.width, y: 0))
            p.addCurve(to: CGPoint(x: rect.width - shoulder, y: shoulder), control1: CGPoint(x: rect.width - 5, y: 0), control2: CGPoint(x: rect.width - shoulder, y: 2))
            p.addLine(to: CGPoint(x: rect.width - shoulder, y: rect.height - radius))
            p.addCurve(to: CGPoint(x: rect.width - shoulder - radius, y: rect.height), control1: CGPoint(x: rect.width - shoulder, y: rect.height - radius * 0.45), control2: CGPoint(x: rect.width - shoulder - radius * 0.45, y: rect.height))
            p.addLine(to: CGPoint(x: shoulder + radius, y: rect.height))
            p.addCurve(to: CGPoint(x: shoulder, y: rect.height - radius), control1: CGPoint(x: shoulder + radius * 0.45, y: rect.height), control2: CGPoint(x: shoulder, y: rect.height - radius * 0.45))
            p.addLine(to: CGPoint(x: shoulder, y: shoulder))
            p.addCurve(to: .zero, control1: CGPoint(x: shoulder, y: 2), control2: CGPoint(x: 5, y: 0))
            p.closeSubpath()
        }
    }
}
