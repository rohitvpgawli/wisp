import SwiftUI
import WispCore

/// What Wisp gives back: time saved, words, speaking pace, and the daily rhythm. Computed from local counts only.
struct AnalyticsView: View {
    @ObservedObject var model: Model
    @ViewState private var range: Span = .week
    @ViewState private var hovered: Int?

    enum Span: String, CaseIterable, Identifiable {
        case week = "Week", month = "Month", all = "All"
        var id: String { rawValue }
        var days: Int? { switch self { case .week: 7; case .month: 30; case .all: nil } }
        var phrase: String { switch self { case .week: "this week"; case .month: "this month"; case .all: "so far" } }
    }

    private var usage: [DayUsage] { model.saved.usage ?? [] }
    private var summary: Usage.Summary { Usage.summary(usage, lastDays: range.days) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                pageHeading("Your time back", "What dictating has given you, counted on this Mac.")
                Spacer()
                Picker("Range", selection: $range) { ForEach(Span.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).frame(width: 180)
            }
            .padding(.bottom, 10)
            if usage.allSatisfy({ $0.words == 0 }) {
                emptyState
            } else {
                // One hero figure — the value Wisp gives back — then two supporting tiles.
                HStack(spacing: 10) {
                    StatTile(label: "Time saved \(range.phrase)", value: Self.duration(summary.secondsSaved), detail: "vs typing at \(Int(Usage.typingWordsPerMinute)) words a minute", trend: savedTrend, hero: true)
                        .frame(maxWidth: .infinity)
                    StatTile(label: "Words dictated", value: Self.compact(summary.words), detail: summary.dictations == 1 ? "in 1 dictation" : "in \(summary.dictations.formatted()) dictations")
                        .frame(width: 140)
                    StatTile(label: "Fixed for you", value: summary.fixes.formatted(), detail: "fillers, repeats and corrections")
                        .frame(width: 140)
                    StatTile(label: "Speaking pace", value: summary.speakingPace.map { "\(Int($0.rounded())) wpm" } ?? "—",
                             detail: summary.timesFasterThanTyping.map { String(format: "%.1f× faster than typing", $0) } ?? "Measured as you dictate")
                        .frame(width: 140)
                }
                .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: 10) {
                    wordsChart
                    activity.frame(width: 214)
                }
                .fixedSize(horizontal: false, vertical: true)
                spendIt
                HStack(alignment: .top, spacing: 10) {
                    bookshelf
                    voice
                    year
                }
                .fixedSize(horizontal: false, vertical: true)
                Text("Counted on this Mac from your dictations. Time saved compares typing at \(Int(Usage.typingWordsPerMinute)) words a minute with the time you actually spent speaking. Everyday comparisons use commonly cited, rounded figures.")
                    .font(.system(size: 10)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Words per day

    /// Daily columns for a week or month; weekly columns for all time beyond a month, so bars stay readable.
    private var weekly: Bool { range == .all && Usage.daysTracked(usage) > 31 }
    private var buckets: [(label: String, words: Int)] {
        let span = range.days ?? max(7, Usage.daysTracked(usage))
        let daily = Usage.dailyWords(usage, count: span)
        guard weekly else { return daily.map { (Self.dayLabel($0.day), $0.words) } }
        return stride(from: 0, to: daily.count, by: 7).map { start in
            let week = daily[start..<min(start + 7, daily.count)]
            return ("Week of " + Self.dayLabel(week.first!.day), week.reduce(0) { $0 + $1.words })
        }
    }
    /// Running total of time saved across the range, for the hero tile's trend line.
    private var savedTrend: [Double] {
        let days = Usage.dailyWords(usage, count: range.days ?? max(7, Usage.daysTracked(usage)))
        let byDay = Dictionary(usage.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        var running = 0.0
        return days.map { entry in
            if let day = byDay[entry.day] {
                running += Usage.Summary(words: day.words, dictations: day.dictations, speakingSeconds: day.speakingSeconds, timedWords: day.timedWords).secondsSaved
            }
            return running
        }
    }
    private var wordsChart: some View {
        let data = buckets
        let peak = max(1, data.map(\.words).max() ?? 1)
        let average = data.isEmpty ? 0 : data.reduce(0) { $0 + $1.words } / data.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(weekly ? "Words per week" : "Words per day").font(.system(size: 11, weight: .medium))
                Spacer()
                // Hover readout: the bar's exact value; otherwise the average for the range.
                Group {
                    if let index = hovered, data.indices.contains(index) {
                        Text("\(data[index].label) · \(data[index].words.formatted()) words")
                    } else {
                        Text("avg \(average.formatted())")
                    }
                }.font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                let slot = geometry.size.width / CGFloat(max(1, data.count))
                let barWidth = min(24, max(2, slot - 2))
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(data.enumerated()), id: \.offset) { index, bucket in
                        let height = bucket.words == 0 ? 0 : max(3, geometry.size.height * CGFloat(bucket.words) / CGFloat(peak))
                        ZStack(alignment: .bottom) {
                            Color.clear
                            UnevenRoundedRectangle(topLeadingRadius: min(4, height / 2), topTrailingRadius: min(4, height / 2), style: .continuous)
                                .fill(WispStyle.accent.opacity(hovered == nil || hovered == index ? 1 : 0.45))
                                .frame(width: barWidth, height: height)
                        }
                        .frame(width: slot)
                        .contentShape(Rectangle())
                        .onHover { inside in hovered = inside ? index : (hovered == index ? nil : hovered) }
                        .accessibilityElement()
                        .accessibilityLabel("\(bucket.label): \(bucket.words) words")
                    }
                }
                .overlay(alignment: .bottom) { Rectangle().fill(WispStyle.line).frame(height: 1) }
                .animation(.easeOut(duration: 0.25), value: range)
            }
            .frame(minHeight: 84, maxHeight: .infinity)
            axisLabels(data)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(WispStyle.line, lineWidth: 1))
    }

    /// Weekday initials under a week's bars; first and last dates for longer ranges.
    @ViewBuilder private func axisLabels(_ data: [(label: String, words: Int)]) -> some View {
        Group {
            if range == .week {
                HStack(spacing: 0) {
                    ForEach(Array(Usage.dayKeys(endingAt: Date(), count: 7).enumerated()), id: \.offset) { _, key in
                        Text(Usage.parse(key).map { $0.formatted(.dateTime.weekday(.narrow)) } ?? "").frame(maxWidth: .infinity)
                    }
                }
            } else {
                HStack {
                    Text(data.first.map { $0.label.replacingOccurrences(of: "Week of ", with: "") } ?? "")
                    Spacer()
                    Text("Today")
                }
            }
        }
        .font(.system(size: 9.5)).foregroundStyle(.tertiary)
    }

    // MARK: Last 28 days

    private var activity: some View {
        let days = Usage.dailyWords(usage, count: 28)
        let active = days.filter { $0.words > 0 }
        let sorted = active.map(\.words).sorted()
        // Sequential steps of the accent by quartile of active days, so one big day doesn't wash out the rest.
        func level(_ words: Int) -> Double {
            guard words > 0, !sorted.isEmpty else { return 0 }
            let rank = Double(sorted.firstIndex(where: { $0 >= words }) ?? 0) / Double(max(1, sorted.count - 1))
            return [0.35, 0.55, 0.78, 1][min(3, Int(rank * 4))]
        }
        let streak = Usage.streak(usage)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Last 28 days").font(.system(size: 11, weight: .medium))
                Spacer()
                Text("\(active.count) of 28").font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 4), count: 7), spacing: 4) {
                ForEach(days, id: \.day) { day in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(day.words > 0 ? WispStyle.accent.opacity(level(day.words)) : Color.primary.opacity(0.06))
                        .frame(width: 22, height: 22)
                        .overlay {
                            if day.day == Usage.dayKey(Date()) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.primary.opacity(0.45), lineWidth: 1.5)
                            }
                        }
                        .help("\(Self.dayLabel(day.day)) · \(day.words.formatted()) words")
                        .accessibilityLabel("\(Self.dayLabel(day.day)): \(day.words) words")
                }
            }
            Text(streak > 1 ? "\(streak)-day streak" : streak == 1 ? "Dictated today" : "No dictation today yet")
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(WispStyle.line, lineWidth: 1))
    }

    // MARK: In real life

    /// What the saved time could have paid for, plus the next thing it's working towards.
    private var spendIt: some View {
        let ideas = TimeBack.ideas(for: summary.secondsSaved)
        let goal = TimeBack.nextGoal(after: summary.secondsSaved)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("What you could do with it").font(.system(size: 11, weight: .medium))
                Spacer()
                Text("with the time saved \(range.phrase)").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            if ideas.isEmpty {
                Text("Not quite enough for a coffee break yet. Keep talking.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    ForEach(ideas, id: \.activity.many) { idea in
                        HStack(spacing: 12) {
                            Image(systemName: idea.activity.symbol)
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(WispStyle.accent)
                                .frame(width: 38, height: 38)
                                .background(WispStyle.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(idea.count.formatted()).font(.system(size: 22, weight: .semibold).monospacedDigit())
                                Text(idea.label).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("Next up:").foregroundStyle(.secondary)
                    Text(goal.count > 1 ? "\(goal.count) \(goal.activity.many)" : "a \(goal.activity.one)").fontWeight(.medium)
                    Spacer()
                    Text("\(Self.duration(goal.secondsToGo)) to go").foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.system(size: 10.5))
                ProgressBar(value: goal.progress)
            }
        }
        .modifier(Card())
    }

    /// The words dictated next to well-known books.
    private var bookshelf: some View {
        let shelf = TimeBack.shelf(words: summary.words)
        return VStack(alignment: .leading, spacing: 8) {
            Label("On the bookshelf", systemImage: "books.vertical.fill").font(.system(size: 11, weight: .medium))
                .labelStyle(AccentLabel())
            if let passed = shelf.passed {
                Text(shelf.times > 1 ? "\(shelf.times)× \(passed.title)" : "Longer than \(passed.title)")
                    .font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("\(summary.words.formatted()) words and counting").font(.system(size: 13, weight: .semibold))
            }
            Spacer(minLength: 0)
            if let next = shelf.next {
                Text("\(Int((shelf.progress * 100).rounded(.down)))% of the way to \(next.title)")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ProgressBar(value: shelf.progress)
            } else {
                Text("You've out-written Tolstoy.").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
        }
        .modifier(Card())
    }

    /// Speaking pace in familiar terms, and the keys never pressed.
    private var voice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Your voice", systemImage: "waveform").font(.system(size: 11, weight: .medium)).labelStyle(AccentLabel())
            Text(summary.speakingPace.map(TimeBack.paceLikeness) ?? "Your pace shows after a few dictations")
                .font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text("\(Self.compact(TimeBack.keystrokes(words: summary.words))) keystrokes your fingers skipped")
                .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .modifier(Card())
    }

    /// The all-time daily rate stretched over a year, in workdays.
    private var year: some View {
        let all = Usage.summary(usage, lastDays: nil)
        let perYear = TimeBack.perYear(secondsSaved: all.secondsSaved, daysTracked: Usage.daysTracked(usage))
        return VStack(alignment: .leading, spacing: 8) {
            Label("A year at this pace", systemImage: "calendar").font(.system(size: 11, weight: .medium)).labelStyle(AccentLabel())
            if let perYear {
                let workdays = perYear / (8 * 3600)
                Text("\(Self.duration(perYear)) back").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Text(workdays >= 1 ? "About \(Int(workdays.rounded())) full workday\(Int(workdays.rounded()) == 1 ? "" : "s") off" : "Enough for \(TimeBack.ideas(for: perYear, limit: 1).first.map { "\($0.count) \($0.label)" } ?? "a breather")")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Give it a week").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Text("A forecast appears after seven days of dictating.").font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .modifier(Card())
    }

    private var emptyState: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.bar.xaxis").font(.system(size: 18, weight: .light)).foregroundStyle(WispStyle.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("Your first dictation starts the count").font(.system(size: 12, weight: .medium))
                Text("Time saved, words and speaking pace appear here, worked out on this Mac.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: Formatting

    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if seconds < 60 { return "\(Int(seconds.rounded())) sec" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 || hours >= 10 ? "\(hours)h" : "\(hours)h \(rest)m"
    }
    static func compact(_ value: Int) -> String {
        switch value {
        case ..<10_000: return value.formatted()
        case ..<1_000_000: return String(format: "%.1fK", Double(value) / 1000).replacingOccurrences(of: ".0K", with: "K")
        default: return String(format: "%.1fM", Double(value) / 1_000_000).replacingOccurrences(of: ".0M", with: "M")
        }
    }
    static func dayLabel(_ key: String) -> String {
        guard let date = Usage.parse(key) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// A headline number with one line of context and an optional trend line (single series, so no legend).
struct StatTile: View {
    let label: String
    let value: String
    let detail: String
    var trend: [Double]? = nil
    /// The one figure the section leads with: larger, with its trend.
    var hero = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 16) {
                Text(value).font(.system(size: hero ? 34 : 24, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                if let trend, trend.count > 1 { Sparkline(values: trend).frame(height: 26).padding(.bottom, 6) }
            }
            Spacer(minLength: 0)
            Text(detail).font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(WispStyle.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// The Analytics card surface.
private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(WispStyle.line, lineWidth: 1))
    }
}

private struct AccentLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(WispStyle.accent).font(.system(size: 10.5, weight: .semibold))
            configuration.title
        }
    }
}

/// A thin accent track, filled to `value` (0–1).
private struct ProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.07))
                Capsule().fill(WispStyle.accent).frame(width: max(6, geometry.size.width * CGFloat(min(1, max(0, value)))))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityValue("\(Int((min(1, max(0, value)) * 100).rounded())) percent")
    }
}

struct Sparkline: View {
    let values: [Double]
    var body: some View {
        GeometryReader { geometry in
            let peak = max(values.max() ?? 0, 1)
            Path { path in
                guard values.count > 1 else { return }
                for (index, value) in values.enumerated() {
                    let point = CGPoint(x: geometry.size.width * CGFloat(index) / CGFloat(values.count - 1),
                                        y: geometry.size.height * (1 - CGFloat(value / peak)))
                    index == 0 ? path.move(to: point) : path.addLine(to: point)
                }
            }
            .stroke(WispStyle.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
