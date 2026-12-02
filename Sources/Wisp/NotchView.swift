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

/// While listening, light spills out from under the notch's outer edge onto the screen; the notch itself stays pure black
/// (it's drawn on top). Below the bottom edge hangs an aurora: two soft, continuous ribbons of light, a green-teal one in front
/// of a deeper violet one, whose lower edges undulate in slow, overlapping waves. The voice feeds it: as you speak the
/// ribbons swell, brighten and flow faster; in pauses they settle into a faint, slow drift.
///
/// Built to stay smooth: the edge halo is a fixed blurred mask, and each ribbon is one filled path of 64 points, so a frame
/// is two small paths and one blur on the GPU. The voice is smoothed here per frame, not through SwiftUI animations, so the
/// microphone's ~20 updates a second flow as one motion.
struct NotchGlow: View {
    let outline: UnevenRoundedRectangle
    let level: Double
    /// Along the menu bar the light fades out toward the top, so it seems to come from below the notch.
    var attached = true
    /// Snapshots only: pins the aurora's phase and the smoothed voice.
    var pinned: (phase: Double, voice: Double)? = nil
    /// How far the light reaches past the edge. The HUD window keeps this much room around the shape.
    static let reach: CGFloat = 78
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var motion = Motion()

    private static let green = Color(red: 0.36, green: 1.00, blue: 0.62)
    private static let teal = Color(red: 0.25, green: 0.92, blue: 0.82)
    private static let cyan = Color(red: 0.35, green: 0.78, blue: 1.00)
    private static let violet = Color(red: 0.62, green: 0.45, blue: 1.00)
    private static let magenta = Color(red: 0.95, green: 0.42, blue: 0.78)
    /// Around the edge: the aurora's colors, drifting slowly.
    private static let halo: [Color] = [green, teal, cyan, violet, magenta, violet, teal, green]
    /// Where a ray leaves the notch: mostly green, with teal and a touch of cyan.
    private static let roots: [Color] = [green, teal, green, cyan, teal, green]
    /// A ray's tip: the violet and rose fringe real auroras have high up.
    private static let tips: [Color] = [violet, magenta, violet, cyan, violet]

    /// Per-frame state kept outside SwiftUI's diffing: the aurora's phase and the smoothed voice.
    final class Motion {
        private var phase = 0.0
        private var voice = 0.0
        private var last: Date?
        func step(to date: Date, level: Double, still: Bool) -> (phase: Double, voice: Double) {
            let dt = min(1.0 / 20, max(0, date.timeIntervalSince(last ?? date)))
            last = date
            // Swells almost at once with a syllable, ebbs gently after it.
            voice += (level - voice) * (1 - exp(-dt / (level > voice ? 0.06 : 0.4)))
            // Auroras move slowly; speaking quickens them, never to a jitter.
            if !still { phase += dt * (0.6 + 2.8 * voice) }
            return (phase, voice)
        }
    }

    /// How far ribbon `ribbon` hangs below the edge at `x` (0 left end, 1 right end), as a share of its full length.
    /// Three sines of different lengths travel along it at different speeds, so the hem folds and never repeats.
    static func depth(_ x: Double, ribbon: Int, phase: Double, voice: Double) -> Double {
        let k = Double(ribbon)
        let taper = pow(sin(.pi * x), 0.35)            // tucks into the corners
        let envelope = 0.45 + 0.55 * sin(.pi * x)       // fullest in the middle, like a voice's waveform
        let wave = 0.5 + 0.5 * (0.55 * sin(x * 6.5 + phase * (1.0 + 0.35 * k) + k * 1.9)
                                + 0.3 * sin(x * 12.5 - phase * 1.3 + k * 0.7)
                                + 0.15 * sin(x * 21 + phase * 2.2 + k * 2.6))
        let resting = 0.14 + 0.08 * sin(phase * 0.5 + x * 5 + k)
        return taper * min(1, resting + voice * envelope * (0.1 + 0.95 * pow(wave, 1.6)))
    }

    /// A ribbon's outline: flat along the notch's edge (hidden under it), its hem following `depth`.
    private static func ribbon(_ index: Int, left: Double, span: Double, edge: Double, length: Double, phase: Double, voice: Double) -> Path {
        Path { path in
            path.move(to: CGPoint(x: left, y: edge - 6))
            for step in 0...64 {
                let x = Double(step) / 64
                path.addLine(to: CGPoint(x: left + span * x, y: edge + length * depth(x, ribbon: index, phase: phase, voice: voice)))
            }
            path.addLine(to: CGPoint(x: left + span, y: edge - 6))
            path.closeSubpath()
        }
    }

    var body: some View {
        let reach = Self.reach
        let level = min(1, max(0, level))
        ZStack {
            // The steady halo: a lit rim and soft glow all round the edge, in the aurora's colors.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { frame in
                let turn = reduceMotion ? 0.1 : frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 18) / 18
                AngularGradient(colors: Self.halo, center: UnitPoint(x: 0.5, y: 0.3), angle: .degrees(turn * 360))
            }
            .mask {
                ZStack {
                    outline.fill(.white).blur(radius: 16).offset(y: 5).opacity(0.3)
                    outline.fill(.white).blur(radius: 5).offset(y: 1.5).opacity(0.55)
                    outline.stroke(.white, lineWidth: 2.5).blur(radius: 0.8).opacity(0.8)
                }
                .padding(reach)
            }
            // The aurora: two ribbons hanging from the bottom edge.
            GeometryReader { geometry in
                let size = geometry.size
                let edge = size.height - reach
                let left = reach + 10, span = size.width - 2 * (reach + 10)
                // Shorter than the reach, so the softened hems fade out before the window's edge instead of being cut.
                let length = reach - 16
                TimelineView(.animation(minimumInterval: 1 / 60, paused: false)) { frame in
                    let state = pinned ?? motion.step(to: frame.date, level: level, still: reduceMotion)
                    let drift = reduceMotion ? 0 : frame.date.timeIntervalSinceReferenceDate / 22
                    let front = (0...5).map { Self.loop(Self.roots, at: Double($0) / 5 * 0.7 + drift) }
                    let back = (0...5).map { Self.loop(Self.tips, at: Double($0) / 5 * 0.6 - drift * 0.7) }
                    ZStack {
                        // Behind: the violet fringe, hanging deeper.
                        Self.ribbon(1, left: left, span: span, edge: edge, length: length, phase: state.phase, voice: state.voice)
                            .fill(LinearGradient(colors: back, startPoint: .leading, endPoint: .trailing))
                            .opacity(0.4 + 0.4 * state.voice)
                        // In front: the green-teal curtain, shorter and brighter.
                        Self.ribbon(0, left: left, span: span, edge: edge, length: length * 0.78, phase: state.phase, voice: state.voice)
                            .fill(LinearGradient(colors: front, startPoint: .leading, endPoint: .trailing))
                            .opacity(0.5 + 0.35 * state.voice)
                    }
                    // Bright where the light leaves the notch, fading out toward the hem.
                    .mask(LinearGradient(stops: [.init(color: .white, location: edge / size.height),
                                                 .init(color: .white.opacity(0.5), location: (edge + length * 0.4) / size.height),
                                                 .init(color: .clear, location: (edge + length) / size.height)],
                                         startPoint: .top, endPoint: .bottom))
                    .compositingGroup()
                    .blur(radius: 9)
                    // The edge itself runs hot while you speak: a fine bright line where the light leaves the notch.
                    .overlay {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.2),
                                               .init(color: .white, location: 0.8), .init(color: .clear, location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: size.width - 2 * reach - 30, height: 1.5)
                            .blur(radius: 1)
                            .opacity(0.1 + 0.45 * state.voice)
                            .position(x: size.width / 2, y: edge + 0.5)
                    }
                }
            }
        }
        .mask {
            VStack(spacing: 0) {
                if attached { LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom).frame(height: reach + 26) }
                Color.white
            }
        }
        .padding(-reach)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A palette as a loop: 0 and 1 are the same color.
    private static func loop(_ palette: [Color], at position: Double) -> Color {
        let colors = palette + [palette[0]]
        let p = position - floor(position)
        let scaled = p * Double(colors.count - 1)
        let index = min(colors.count - 2, Int(scaled))
        return colors[index].mix(with: colors[index + 1], by: scaled - Double(index))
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
        // Folded for appearing or hiding: just the camera housing, or a sliver on a screen without one.
        if model.folded { return gap(camera: camera, attached: attached, compact: true) }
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
                        Self.haptic()
                        if model.phase == .ready { model.begin() } else { model.expanded.toggle() }
                    }, stop: {
                        Self.haptic()
                        if model.phase == .listening { model.finish() } else if model.phase == .ready { model.begin() } else { model.expanded.toggle() }
                    })
                }
            }
            // At rest the header keeps its wings-out width, so tucking crops the wings behind the camera instead of squeezing them.
            .frame(width: compact ? Self.compactWidth(model, camera: cameraWidth, attached: attached) : nil)
            // The wings' mark and shortcut fade in as they unfold, and out as they fold away.
            .opacity(compact && model.folded ? 0 : 1)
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
            // Light first, then the black body over it, so the glow only ever shows outside the edge.
            if model.phase == .listening {
                NotchGlow(outline: outline, level: model.voiceGlowLevel, attached: attached)
                    .transition(.opacity.animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.5)))
            }
            outline.fill(.black)
                // Folded at rest the header is see-through and takes no clicks, so the notch itself starts dictation.
                .onTapGesture { if model.phase == .ready && Self.isCompact(model) { Self.haptic(); model.begin() } }
        }
        // Appearing and hiding at rest: a slower, softer unfold and fold. Listed first so it wins over the shape spring below.
        .animation(reduceMotion ? .easeOut(duration: 0.15) : model.folded ? .smooth(duration: 0.42) : .spring(response: 0.6, dampingFraction: 0.82), value: model.folded)
        // One continuous shape: the pill springs wide when a session starts and settles back when it ends.
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.86), value: shape)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.84), value: model.showsBody)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.84), value: Self.isLive(model))
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.9), value: Self.bodyHeight(for: model, width: width))
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
        .padding(.top, Self.glowTop(attached: attached))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
    /// A click on the Force Touch trackpad for every click, tap or swipe on the notch. macOS plays it only while a finger is
    /// on the trackpad, which is exactly when the notch is clicked, so starting from the Fn key stays silent.
    static func haptic() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    /// Room the window keeps around the shape for the glow. Attached to the notch there's nothing above the screen's edge.
    static let glowMargin: CGFloat = NotchGlow.reach
    static func glowTop(attached: Bool) -> CGFloat { attached ? 0 : glowMargin }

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
