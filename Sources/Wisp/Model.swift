import AppKit
import SwiftUI
import Combine
import WispCore
import Speech

struct Entry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var text: String
    var app: String
    /// Sentences inserted in this hands-free session (nil for entries saved before sessions existed).
    var sentences: Int?
}
struct SavedState: Codable {
    var dictionary: [Replacement] = []
    var snippets: [Replacement] = []
    var history: [Entry] = []
    /// Daily totals behind Analytics. Counts only, kept even when history is off or cleared. Nil in files saved before Analytics.
    var usage: [DayUsage]?
    init() {}
    /// Missing keys fall back to defaults, so a file from an older or newer version still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dictionary = try c.decodeIfPresent([Replacement].self, forKey: .dictionary) ?? []
        snippets = try c.decodeIfPresent([Replacement].self, forKey: .snippets) ?? []
        history = try c.decodeIfPresent([Entry].self, forKey: .history) ?? []
        usage = try c.decodeIfPresent([DayUsage].self, forKey: .usage)
    }
}

@MainActor final class Model: ObservableObject {
    enum Phase: String { case delivered = "Paste sent", ready = "Ready", preparing = "Preparing", listening = "Listening", finishing = "Finishing", review = "Review", recovery = "Text saved" }
    /// How long the shortcut must be held before release means "finish" rather than "keep listening hands-free".
    static let holdThreshold: TimeInterval = 0.5
    /// Hands-free dictation is dismissed if nothing is heard for this long after the recognizer is ready.
    static let noSpeechTimeout: TimeInterval = 8
    /// A hands-free session ends quietly after this long without speech once something has been inserted.
    static let sessionIdleTimeout: TimeInterval = 20
    /// Upper bound for one session, as a safety net for a forgotten open microphone.
    static let sessionLimit: TimeInterval = 15 * 60
    /// After a session, the notch rests in a quiet "Ready" state this long before tucking away.
    static let idleLinger: TimeInterval = 120
    @Published var expanded = false
    @Published var isPreview = false
    @Published var audioLevel: Double = 0
    @Published var startedAt: Date?
    @Published var targetName = "your app"
    @Published var copied = false
    /// True while the shortcut is physically held (push-to-talk). Auto-stop waits until it is released.
    @Published var held = false
    @Published var phase: Phase = .ready
    /// Everything recognized so far; `volatileTail` is the trailing part that may still be revised.
    @Published var transcript = ""
    @Published var volatileTail = ""
    /// 0 while speaking, rising to 1 as a pause approaches the auto-stop point.
    @Published var pauseProgress: Double = 0
    @Published var message = ""
    /// Sentences inserted so far in this session, and a brief flag after each one for the notch.
    @Published var sentencesInserted = 0
    @Published var justInserted = false
    /// Briefly true after "scratch that" removed the last sentence.
    @Published var justRemoved = false
    /// What cleanup removed from the sentence just inserted, shown crossed out for a moment.
    @Published var receipt: [Receipt.Mark]?
    /// The resting pill shown between sessions.
    @Published var idleVisible = false
    /// Asks the Wisp window to switch to a tab, e.g. from the menu bar's Settings… item.
    @Published var requestedTab: String?
    private var idleTimer: Task<Void, Never>?
    @Published var saved = SavedState()
    @Published var shortcut: Shortcut = Model.loadShortcut(key: "shortcut", fallback: .standard)
    @Published var notesShortcut: Shortcut = Model.loadShortcut(key: "notesShortcut", fallback: .notesStandard)
    @Published var pauseDuration = UserDefaults.standard.object(forKey: "pauseDuration") as? Double ?? 1.5 { didSet { UserDefaults.standard.set(pauseDuration, forKey: "pauseDuration") } }
    /// Languages the person dictates in (BCP-47), at most two. With two, each sentence goes to the more confident recognizer.
    @Published var languages: [String] = UserDefaults.standard.stringArray(forKey: "languages") ?? [Locale.preferredLanguages.first ?? "en-US"] {
        didSet { UserDefaults.standard.set(languages, forKey: "languages") }
    }
    /// Every language Apple can transcribe on this Mac, for the Settings picker.
    @Published var availableLanguages: [String] = []
    /// Language of the sentence most recently recognized, for language-aware cleanup.
    private(set) var lastLocale = ""
    @Published var microphoneUID = UserDefaults.standard.string(forKey: "microphoneUID") ?? "" { didSet { UserDefaults.standard.set(microphoneUID, forKey: "microphoneUID") } }
    @Published var reviewFirst = UserDefaults.standard.bool(forKey: "review") { didSet { UserDefaults.standard.set(reviewFirst, forKey: "review") } }
    @Published var copyOnly = UserDefaults.standard.bool(forKey: "copyOnly") { didSet { UserDefaults.standard.set(copyOnly, forKey: "copyOnly") } }
    @Published var cleanup = UserDefaults.standard.object(forKey: "cleanup") as? Bool ?? true { didSet { UserDefaults.standard.set(cleanup, forKey: "cleanup") } }
    /// Experimental: Apple's on-device AI resolves self-corrections ("Friday, no wait, Thursday"). Off by default;
    /// the small model handles simple corrections but not ones spanning sentences.
    @Published var aiCorrections = UserDefaults.standard.bool(forKey: "aiCorrections") { didSet { UserDefaults.standard.set(aiCorrections, forKey: "aiCorrections") } }
    enum CleanupLevel: Hashable {
        case none, standard, smart
        var detail: String {
            switch self {
            case .none: return "Your exact words as heard. Only your own dictionary, snippets and spoken commands apply."
            case .standard: return "Removes um, uh and repeated words, formats numbers and times, and spells tech names right. Never changes your meaning."
            case .smart: return "Standard, plus Apple’s on-device AI turns “Friday, no wait, Thursday” into “Thursday”. Adds about half a second to corrected sentences."
            }
        }
    }
    /// One setting over the two stored flags, so existing preferences carry over.
    var cleanupLevel: CleanupLevel {
        get { !cleanup ? .none : aiCorrections ? .smart : .standard }
        set { cleanup = newValue != .none; aiCorrections = newValue == .smart }
    }
    @Published var commands = UserDefaults.standard.bool(forKey: "commands") { didSet { UserDefaults.standard.set(commands, forKey: "commands") } }
    @Published var keepHistory = UserDefaults.standard.object(forKey: "history") as? Bool ?? true { didSet { UserDefaults.standard.set(keepHistory, forKey: "history") } }
    @Published var sound = UserDefaults.standard.object(forKey: "sound") as? Bool ?? true { didSet { UserDefaults.standard.set(sound, forKey: "sound") } }
    /// Bump to show the welcome guide again after it changes meaningfully.
    static let onboardingVersion = 1
    /// Whether the welcome guide is done. People who opened Wisp before the guide existed are already set up.
    @Published var onboarded = UserDefaults.standard.integer(forKey: "onboardingVersion") >= Model.onboardingVersion || UserDefaults.standard.bool(forKey: "hasOpenedWisp") {
        didSet { UserDefaults.standard.set(onboarded ? Self.onboardingVersion : 0, forKey: "onboardingVersion"); UserDefaults.standard.removeObject(forKey: "hasOpenedWisp") }
    }
    var showHUD: (() -> Void)?
    var hideHUD: (() -> Void)?
    /// Registers a global shortcut for one action; false when another app owns it.
    var registerShortcut: ((Shortcut, HotkeyAction) -> Bool)?
    var suspendShortcut: ((HotkeyAction) -> Void)?
    /// Meeting notes, started from the bottom launcher or the menu bar.
    let notetaker = Notetaker()
    /// Wisp Notes is starting or recording.
    @Published private(set) var notesActive = false
    private var subscriptions = Set<AnyCancellable>()
    private let speech = SpeechSession()
    private let smartCleanup = SmartCleanup()
    private var destination: Insertion.Destination?
    private var token = UUID()
    private var pendingStop = false
    private var holdStart: Date?
    /// Tracks the physical key so auto-repeat presses while holding aren't read as "press again to finish".
    private var keyDown = false
    private var startTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var endpointer: Task<Void, Never>?
    // Endpointing evidence
    private var lastEvidence = Date()
    /// Last time new words appeared. Between sentences only words count, so keyboard clicks can't keep the mic open.
    private var lastWords = Date()
    private var recognizerReadyAt: Date?
    private var detectorReporting = false
    private var noiseGate = NoiseGate()
    // Hands-free session
    private var committing = false
    private var finishRequested = false
    private var sessionEntry: UUID?
    private var lastInserted: (text: String, destination: Insertion.Destination)?
    /// Sentences that had nowhere to go (no text field in focus), shown to copy when the session ends.
    private var unplaced: [String] = []
    private var unplacedReason = NotTyped.noField
    /// macOS's Accessibility prompt is shown at most once per session.
    private var permissionAsked = false
    /// Set after each inserted sentence: the next one targets wherever the person is typing when they start it.
    private var needsTarget = false
    /// When the current sentence's speech began, for measuring speaking time (thinking pauses excluded).
    private var sentenceStart: Date?
    /// The "add your language" hint shows at most once per session.
    private var languageHintShown = false
    /// Below this, a sentence probably wasn't in any language Wisp is listening for.
    static let lowConfidence = 0.5
    static let noTarget = "Copy when done"
    private let path = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Wisp/state.json")
    var active: Bool { [.preparing, .listening, .finishing].contains(phase) }
    /// Review and copy-only modes handle one dictation at a time; otherwise a pause inserts the sentence and listening continues.
    var smartCleanupAvailable: Bool { smartCleanup.isAvailable }
    var continuous: Bool { !reviewFirst && !copyOnly }
    /// Whether the notch should show its lower panel.
    var showsBody: Bool {
        if isPreview { return [.listening, .finishing, .review, .recovery].contains(phase) }
        if expanded || [.review, .recovery].contains(phase) { return true }
        if phase == .delivered { return receipt != nil || !message.isEmpty }
        return [.listening, .finishing].contains(phase) && !(transcript.isEmpty && message.isEmpty && receipt == nil)
    }

    init() {
        notetaker.onImport = { [weak self] in self?.importRecording($0) }
        loadSaved()
        Task { [weak self] in
            let ids = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
            self?.availableLanguages = ids.sorted { Self.languageName($0).localizedStandardCompare(Self.languageName($1)) == .orderedAscending }
        }
        if saved.usage == nil {
            // First run with Analytics: count what history already holds (no timing, so pace starts fresh).
            var usage: [DayUsage] = []
            for entry in saved.history { Usage.add(words: Usage.wordCount(entry.text), speakingSeconds: nil, newDictation: true, on: entry.date, to: &usage) }
            saved.usage = usage
            if !saved.history.isEmpty { persist() }
        }
        message = idleMessage
        // While Wisp Notes records, the notch shows only that (a red waveform) and dictation stays off.
        notetaker.$state.map { state -> Bool in
            switch state { case .starting, .recording: return true; default: return false }
        }
        .removeDuplicates().dropFirst()
        .sink { [weak self] active in
            guard let self else { return }
            notesActive = active
            if active {
                if self.active { cancel() }
                idleTimer?.cancel(); idleVisible = false
                showHUD?()
            } else if phase == .ready { showIdle() }
        }.store(in: &subscriptions)
        speech.onLevel = { [weak self] level in self?.heard(level: level) }
        speech.onText = { [weak self] final, tail in
            guard let self, phase == .listening || phase == .finishing else { return }
            // The recognizer sometimes emits bare punctuation between sentences; it isn't speech.
            let text = TextProcessor.hasWords(final + tail) ? final + tail : ""
            let tail = text.isEmpty ? "" : tail
            if text != transcript { lastEvidence = Date(); lastWords = Date() }
            // Each new sentence goes wherever the person is typing when they start saying it.
            if !text.isEmpty && sentenceStart == nil { sentenceStart = Date() }
            if needsTarget, !text.isEmpty {
                needsTarget = false
                destination = Insertion.capture()
                if let name = destination?.name { targetName = name }
            }
            if !text.isEmpty { receipt = nil }   // The next sentence takes over from the receipt.
            transcript = text; volatileTail = tail
        }
        speech.onVoiceActivity = { [weak self] speaking in
            guard let self else { return }
            detectorReporting = true
            if speaking { lastEvidence = Date(); if sentenceStart == nil && self.phase == .listening { sentenceStart = Date() } }
        }
        speech.onReady = { [weak self] in self?.recognizerReadyAt = Date() }
        speech.onStatus = { [weak self] in self?.message = $0 }
        speech.onFailure = { [weak self] error in self?.recover(error) }
        speech.onInterrupted = { [weak self] in
            guard let self else { return }
            if phase == .listening { message = "Microphone changed. Finishing with what was heard…"; finish() }
            else if phase == .preparing { recover("The microphone changed while starting. Try again.") }
        }
    }
    /// "Hindi (India)", or a friendlier name for the mixed Indian model.
    static func languageName(_ id: String) -> String {
        if id.hasPrefix("mul") { return "Indian languages + English (mixed)" }
        return Locale.current.localizedString(forIdentifier: id) ?? id
    }
    /// "English" for a chip — with the region only when two chosen languages would otherwise read the same.
    static func shortLanguageName(_ id: String, among chosen: [String]) -> String {
        if id.hasPrefix("mul") { return "Indian + English" }
        let locale = Locale(identifier: id)
        let language = locale.language.languageCode?.identifier ?? id
        let name = Locale.current.localizedString(forLanguageCode: language) ?? id
        let clash = chosen.filter { Locale(identifier: $0).language.languageCode?.identifier == language }.count > 1
        guard clash, let region = locale.region?.identifier else { return name }
        return "\(name) (\(region))"
    }
    func toggleLanguage(_ id: String) {
        if let index = languages.firstIndex(of: id) { if languages.count > 1 { languages.remove(at: index) } }
        else { languages = Array((languages + [id]).suffix(WispCore.Languages.maxSelected)) }
    }
    var idleMessage: String { "Press \(shortcut.display) to dictate." }

    // MARK: Shortcut

    func press() {
        guard !keyDown else { return }
        keyDown = true
        // Wisp Notes is recording: the shortcut does nothing.
        guard !notesActive else { return }
        if active { holdStart = nil; held = false; finish(); return }
        holdStart = Date(); held = true
        begin()
    }
    func release() {
        keyDown = false
        guard let start = holdStart else { return }
        holdStart = nil; held = false
        guard active else { return }
        if Date().timeIntervalSince(start) >= Self.holdThreshold { finish() }
        else { lastEvidence = Date(); lastWords = Date() }   // A tap: keep listening hands-free; the pause clock starts now.
    }
    func shortcut(for action: HotkeyAction) -> Shortcut {
        action == .dictate ? shortcut : notesShortcut
    }
    /// Validates, registers, and saves a new shortcut. Returns an explanation when it can't be used.
    func setShortcut(_ new: Shortcut, for action: HotkeyAction = .dictate) -> String? {
        let current = shortcut(for: action)
        let other = shortcut(for: action == .dictate ? .notes : .dictate)
        if let problem = new.problem { _ = registerShortcut?(current, action); return problem }
        if new == other { return "\(new.display) is already used for \(action == .dictate ? "the notetaker" : "dictation"). Try a different combination." }
        guard registerShortcut?(new, action) ?? false else {
            _ = registerShortcut?(current, action)
            return "\(new.display) is already used by another app. Try a different combination."
        }
        let key: String
        if action == .dictate { shortcut = new; key = "shortcut" } else { notesShortcut = new; key = "notesShortcut" }
        if let data = try? JSONEncoder().encode(new) { UserDefaults.standard.set(data, forKey: key) }
        if phase == .ready { message = idleMessage }
        return nil
    }
    private static func loadShortcut(key: String, fallback: Shortcut) -> Shortcut {
        guard let data = UserDefaults.standard.data(forKey: key), let stored = try? JSONDecoder().decode(Shortcut.self, from: data) else { return fallback }
        return stored
    }

    // MARK: Dictation

    func begin() {
        guard !active || isPreview, !notesActive else { return }
        idleTimer?.cancel(); idleVisible = false
        // A new press always starts fresh, dismissing any result still on screen.
        if phase != .ready || isPreview { reset() }
        if cleanup && aiCorrections { smartCleanup.prewarm() }
        destination = Insertion.capture()
        targetName = destination?.name ?? Self.noTarget
        Log.insertion.notice("Dictation target at start: \(self.destination?.name ?? "none (Wisp was active)", privacy: .public)")
        phase = .preparing; message = ""; pendingStop = false
        let session = UUID(); token = session
        showHUD?()
        startTask = Task {
            do {
                try await speech.start(microphoneUID: microphoneUID, locales: languages)
                guard token == session else { return }
                phase = .listening; startedAt = Date(); lastEvidence = Date(); lastWords = Date()
                if sound { NSSound(named: "Tink")?.play() }
                watchdog = Task {
                    try? await Task.sleep(for: .seconds(Self.sessionLimit))
                    guard !Task.isCancelled, token == session, phase == .listening else { return }
                    message = "Sessions stop after 15 minutes."
                    finish()
                }
                startEndpointing(session)
                if pendingStop { finish() }
            } catch {
                guard token == session, !(error is CancellationError) else { return }
                recover(error.localizedDescription)
            }
        }
    }
    /// Hands-free auto-stop. Runs only while the shortcut is not held.
    private func startEndpointing(_ session: UUID) {
        endpointer = Task {
            while !Task.isCancelled, token == session, phase == .listening {
                try? await Task.sleep(for: .milliseconds(50))
                guard token == session, phase == .listening else { return }
                if isPreview || committing { continue }
                let quiet = sentencesInserted > 0 || !unplaced.isEmpty ? Self.sessionIdleTimeout : Self.noSpeechTimeout
                // Mid-sentence, sound counts as still talking; between sentences, only new words do.
                switch Endpointing.decide(now: Date(), lastEvidence: transcript.isEmpty ? lastWords : lastEvidence, hasText: !transcript.isEmpty, recognizerReadyAt: recognizerReadyAt,
                                          held: held, pause: pauseDuration, noSpeechTimeout: quiet) {
                case .listen(let progress): if pauseProgress != progress { pauseProgress = progress }
                case .finish:
                    if continuous { await commitSentence(session) } else { finish(); return }
                case .dismiss:
                    Log.speech.info("Quiet for \(quiet, privacy: .public)s; ending session after \(self.sentencesInserted, privacy: .public) sentences")
                    if (sentencesInserted > 0 || !unplaced.isEmpty) && sound { NSSound(named: "Pop")?.play() }
                    if !unplaced.isEmpty { showUnplaced() } else { cancel() }
                    return
                }
            }
        }
    }
    /// Microphone level drives the waveform, and stands in for voice activity only when Apple's detector isn't reporting.
    private func heard(level: Double) {
        guard phase == .listening || phase == .preparing else { return }
        audioLevel = level
        if noiseGate.isSpeech(level) && !detectorReporting { lastEvidence = Date() }
    }
    /// A pause in a hands-free session: insert the sentence and keep listening for the next one.
    private func commitSentence(_ session: UUID) async {
        committing = true; pauseProgress = 0
        let spoken = spokenSeconds()
        defer {
            committing = false
            if finishRequested && token == session { finishRequested = false; finish() }
        }
        do {
            let sentence = try await speech.commitUtterance()
            let raw = sentence.text; lastLocale = sentence.locale
            speech.note(["event": "raw", "text": raw, "locale": sentence.locale])
            guard token == session, phase == .listening else { return }
            lastEvidence = Date(); lastWords = Date()
            if VoiceCommands.isUndo(raw) { await undoLast(session); return }
            let text = await process(raw, locale: sentence.locale)
            guard token == session, phase == .listening else { return }
            // Even with no words, a late period may still belong to the previous sentence.
            try await insertSentence(text.isEmpty ? Segmenting.tidy(raw) : text, said: raw, session: session, spoken: spoken)
        } catch {
            guard token == session, !(error is CancellationError) else { return }
            recover(error.localizedDescription)
        }
    }
    /// Types one sentence, joined naturally to the previous one when it lands in the same field.
    /// Speaking time of the sentence just finished, from its first sign of speech to its last; then starts the next.
    private func spokenSeconds() -> Double? {
        defer { sentenceStart = nil }
        return sentenceStart.map { max(0, lastEvidence.timeIntervalSince($0)) }
    }
    /// Adds to the Analytics totals. Only counts are stored.
    private func tally(_ text: String, spoken: Double?, newDictation: Bool, fixes: Int = 0) {
        var usage = saved.usage ?? []
        Usage.add(words: Usage.wordCount(text), speakingSeconds: spoken, newDictation: newDictation, fixes: fixes, on: Date(), to: &usage)
        saved.usage = usage
        persist()
    }
    private func insertSentence(_ text: String, said: String, session: UUID, spoken: Double? = nil) async throws {
        // Started while Wisp itself was active: type into whatever app is focused now, if any.
        if destination == nil {
            destination = Insertion.capture()
            if let name = destination?.name { targetName = name; Log.insertion.notice("Dictation target at insert: \(name, privacy: .public)") }
        }
        guard let target = destination else {
            // No text field in focus (Finder or Wisp frontmost).
            keepForCopy(text, why: .noField, spoken: spoken, session: session); return
        }
        guard Insertion.trusted else {
            if !permissionAsked { permissionAsked = true; Insertion.requestPermission() }
            keepForCopy(text, why: .noAccessibility, spoken: spoken, session: session); return
        }
        let sameField = lastInserted.map { Insertion.sameField($0.destination, target) } ?? false
        let piece = Segmenting.piece(after: lastInserted?.text, next: text, sameField: sameField)
        speech.note(["event": "insert", "processed": text, "piece": piece, "app": target.name])
        guard !piece.isEmpty else { return }
        await Insertion.waitForModifierRelease()
        guard token == session else { throw CancellationError() }
        let before = Insertion.fieldLength()
        do { try Insertion.insert(piece, into: target) }
        catch {
            Log.insertion.error("Insertion refused: \(error.localizedDescription, privacy: .public)")
            transcript = text; volatileTail = ""
            throw error
        }
        // A paste the field provably didn't take, or one Wisp can't check while secure input may be blocking it, is kept to copy.
        let landed = await Insertion.landed(before: before)
        guard token == session else { throw CancellationError() }
        if landed == false || (landed == nil && Insertion.secureInputOn) {
            Log.insertion.error("Paste not confirmed in \(target.name, privacy: .public) (landed: \(String(describing: landed), privacy: .public), secure input: \(Insertion.secureInputOn, privacy: .public))")
            keepForCopy(text, why: Insertion.secureInputOn ? .secureInput : .notLanded, spoken: spoken, session: session); return
        }
        lastInserted = (piece, target)
        sentencesInserted += 1
        let marks = Receipt.marks(said: Segmenting.tidy(said), inserted: piece.trimmingCharacters(in: .whitespaces))
        tally(piece, spoken: spoken, newDictation: sentencesInserted == 1, fixes: Receipt.fixCount(marks))
        needsTarget = true
        record(piece, app: target.name)
        justInserted = true
        showReceipt(marks, session: session)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if token == session { justInserted = false }
        }
    }
    /// Snippets first (on exactly what was said), then cleanup — the on-device AI when available, otherwise the
    /// simple rules — then dictionary spellings and spoken commands, so cleanup can't undo either.
    private func process(_ raw: String, locale: String) async -> String {
        guard TextProcessor.hasWords(raw) else { return "" }
        if let snippet = TextProcessor.snippet(for: raw, in: saved.snippets) { return snippet }
        // "…Monday, scratch that." takes the sentence back before anything else runs.
        var text = VoiceCommands.applyScratch(Segmenting.tidy(raw))
        guard TextProcessor.hasWords(text) else { return "" }
        if cleanup && aiCorrections, let cleaned = await smartCleanup.clean(text, locale: locale) {
            speech.note(["event": "cleanup", "before": text, "after": cleaned])
            text = cleaned
        }
        // The rules still run after the AI: they only format times and amounts it left in words.
        let processed = TextProcessor.process(text, commands: commands, cleanup: cleanup, dictionary: saved.dictionary, snippets: [])
        // Built-in tech names and acronyms, then near-miss spellings of your terms and the built-in ones.
        guard cleanup else { return processed }
        let tech = TechVocabulary.apply(processed)
        return Vocabulary.correct(tech, terms: saved.dictionary.map(\.written) + TechVocabulary.terms, isWord: Self.isDictionaryWord)
    }
    /// Whether macOS's spell checker knows the word, so near-miss correction leaves it alone.
    private static func isDictionaryWord(_ word: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0).location == NSNotFound
    }
    /// Saves to history. Every sentence of a session accumulates in one entry, persisted as it goes.
    /// "Scratch that": removes the sentence Wisp just inserted, only if the field still ends with exactly that text.
    private func undoLast(_ session: UUID) async {
        guard let last = lastInserted else {
            // The last sentence had nowhere to go; it only needs to leave the text kept for copying.
            if let piece = unplaced.popLast() {
                unrecord(piece); justRemoved = true
                Task { try? await Task.sleep(for: .seconds(1.2)); if token == session { justRemoved = false } }
                return
            }
            show("Nothing to remove yet.", session: session); return
        }
        await Insertion.waitForModifierRelease()
        guard token == session else { return }
        do {
            try Insertion.removeLast(last.text, from: last.destination)
        } catch {
            speech.note(["event": "undo", "removed": false, "reason": error.localizedDescription])
            show(error.localizedDescription, session: session)
            return
        }
        speech.note(["event": "undo", "removed": true, "text": last.text])
        lastInserted = nil
        needsTarget = true
        sentencesInserted = max(0, sentencesInserted - 1)
        unrecord(last.text)
        justRemoved = true
        Task { try? await Task.sleep(for: .seconds(1.2)); if token == session { justRemoved = false } }
    }
    /// Shows what cleanup removed, crossed out, until the next sentence starts or a moment passes.
    private func showReceipt(_ marks: [Receipt.Mark], session: UUID) {
        guard Receipt.fixCount(marks) > 0 else { receipt = nil; return }
        receipt = marks
        Task {
            try? await Task.sleep(for: .seconds(3))
            if token == session && receipt == marks { receipt = nil }
        }
    }
    /// A sentence the recognizer barely understood usually means another language. Suggest adding it, once.
    private func hintLanguageIfUnsure(_ sentence: Sentence, session: UUID) {
        guard !languageHintShown, languages.count < 2, let confidence = sentence.confidence, confidence < Self.lowConfidence,
              Usage.wordCount(sentence.text) >= 3 else { return }
        languageHintShown = true
        speech.note(["event": "languageHint", "confidence": confidence])
        let name = Locale.current.localizedString(forLanguageCode: Locale(identifier: languages.first ?? "en").language.languageCode?.identifier ?? "en") ?? "your language"
        show("That didn’t sound like \(name). Add your language in Wisp Settings.", session: session, for: 5)
    }
    /// A short note in the notch that clears itself.
    private func show(_ note: String, session: UUID, for seconds: Double = 3) {
        message = note
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if token == session && message == note { message = "" }
        }
    }
    /// Takes a removed sentence back out of the session's history entry and the Analytics counts.
    private func unrecord(_ piece: String) {
        var usage = saved.usage ?? []
        Usage.add(words: -Usage.wordCount(piece), speakingSeconds: nil, newDictation: false, on: Date(), to: &usage)
        saved.usage = usage
        if let id = sessionEntry, let index = saved.history.firstIndex(where: { $0.id == id }) {
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            var entry = saved.history[index]
            if entry.text.hasSuffix(trimmed) {
                entry.text = String(entry.text.dropLast(trimmed.count)).trimmingCharacters(in: .whitespaces)
                entry.sentences = max(0, (entry.sentences ?? 1) - 1)
            }
            if entry.text.isEmpty { saved.history.remove(at: index); sessionEntry = nil } else { saved.history[index] = entry }
        }
        persist()
    }
    private func record(_ text: String, app: String) {
        guard keepHistory else { return }
        if let id = sessionEntry, let index = saved.history.firstIndex(where: { $0.id == id }) {
            var entry = saved.history[index]
            entry.text += Segmenting.piece(after: entry.text, next: text, sameField: true)
            if !entry.app.components(separatedBy: ", ").contains(app) { entry.app += ", \(app)" }
            entry.sentences = (entry.sentences ?? 1) + 1
            saved.history[index] = entry
        } else {
            let entry = Entry(text: Segmenting.piece(after: nil, next: text, sameField: true), app: app, sentences: 1)
            sessionEntry = entry.id
            saved.history.insert(entry, at: 0)
            saved.history = Array(saved.history.prefix(100))
        }
        persist()
    }
    func finish() {
        if isPreview { cancel(); return }
        if phase == .preparing { pendingStop = true; return }
        guard phase == .listening else { return }
        if committing { finishRequested = true; return }
        endpointer?.cancel(); watchdog?.cancel()
        phase = .finishing; audioLevel = 0; pauseProgress = 0; held = false
        let spoken = spokenSeconds()
        if sound { NSSound(named: "Pop")?.play() }
        let session = token
        watchdog = Task {
            try? await Task.sleep(for: .seconds(20))
            // A first-run model download can legitimately take longer.
            while !Task.isCancelled, token == session, speech.isDownloadingAssets { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled, token == session, phase == .finishing else { return }
            recover("Finishing took too long. The text received so far is below.")
        }
        Task {
            do {
                let sentence = try await speech.finish()
                let raw = sentence.text; lastLocale = sentence.locale
                guard token == session, phase == .finishing else { return }
                watchdog?.cancel()
                if continuous && VoiceCommands.isUndo(raw) {
                    await undoLast(session)
                    guard token == session else { return }
                    if !unplaced.isEmpty { showUnplaced(); return }
                    if sentencesInserted == 0 { cancel(); return }
                    phase = .delivered; message = ""
                    Task { try? await Task.sleep(for: .seconds(1.2)); if token == session && phase == .delivered { cancel() } }
                    return
                }
                let text = await process(raw, locale: sentence.locale)
                guard token == session, phase == .finishing else { return }
                transcript = text; volatileTail = ""
                if continuous {
                    if !text.isEmpty { try await insertSentence(text, said: raw, session: session, spoken: spoken) }
                    if !unplaced.isEmpty { showUnplaced(); return }
                    guard sentencesInserted > 0 else { cancel(); return }
                    if !languageHintShown { message = "" }
                    phase = .delivered
                    // Hold a little longer when there's something to read: what was cleaned up, or the language hint.
                    let hold = receipt != nil || !message.isEmpty ? 3.0 : 1.2
                    Task {
                        try? await Task.sleep(for: .seconds(hold))
                        if token == session && phase == .delivered { cancel() }
                    }
                    return
                }
                guard !text.isEmpty else { cancel(); return }
                record(text, app: destination?.name ?? "Copy")
                tally(text, spoken: spoken, newDictation: true)
                if copyOnly { Insertion.copy(transcript); phase = .review; message = "Copied. Paste wherever you need it." }
                else if reviewFirst { phase = .review; message = "Review, then insert into \(targetName)." }
                else { await deliver() }
            } catch { if token == session, !(error is CancellationError) { recover(error.localizedDescription) } }
        }
    }
    /// Why a sentence couldn't be typed. Each keeps the words for Copy and says so in plain language.
    enum NotTyped {
        case noField, noAccessibility, notLanded, secureInput
        /// Shown while listening continues.
        var note: String {
            switch self {
            case .noField: return "No text field in focus. Wisp will keep this for you to copy."
            case .noAccessibility: return "Accessibility is off, so Wisp can’t type. It’ll keep your words to copy."
            case .notLanded: return "That sentence didn’t land. Wisp kept it for you to copy."
            case .secureInput: return "Secure keyboard entry is on, so Wisp kept this for you to copy."
            }
        }
        /// Shown under the text when the session ends.
        var summary: String {
            switch self {
            case .noField: return "No text field was in focus, so there was nowhere to type. Copy your text below."
            case .noAccessibility: return "Turn on Wisp in System Settings → Privacy & Security → Accessibility so it can type. Copy your text below."
            case .notLanded: return "The app didn’t take the text. Copy it below and paste it yourself."
            case .secureInput: return "Secure keyboard entry is on (Terminal or a password manager), which can block typing. Copy your text below."
            }
        }
    }
    /// Keeps a sentence that couldn't be typed, to copy when the session ends, and keeps listening.
    private func keepForCopy(_ text: String, why: NotTyped, spoken: Double?, session: UUID) {
        guard TextProcessor.hasWords(text) else { return }
        let piece = Segmenting.piece(after: unplaced.last, next: text, sameField: true)
        speech.note(["event": "unplaced", "processed": text, "reason": "\(why)"])
        unplaced.append(piece); unplacedReason = why
        lastInserted = nil   // "Scratch that" now means this sentence.
        transcript = ""; volatileTail = ""
        tally(piece, spoken: spoken, newDictation: unplaced.count == 1 && sentencesInserted == 0)
        record(piece, app: "Copy")
        needsTarget = true
        if why == .noField { targetName = Self.noTarget }
        show(why.note, session: session)
    }
    /// Ends the session showing the sentences that weren't typed, with Copy.
    private func showUnplaced() {
        endpointer?.cancel(); watchdog?.cancel(); speech.cancel()
        audioLevel = 0; pauseProgress = 0; held = false; receipt = nil
        transcript = unplaced.joined(); volatileTail = ""
        targetName = sentencesInserted > 0 ? "Not inserted" : "Your text"
        phase = .review; message = unplacedReason.summary
        showHUD?()
    }
    func insert() {
        if isPreview { cancel(); return }
        Task { await deliver() }
    }
    private func deliver() async {
        guard !transcript.isEmpty else { return }
        // Started while Wisp itself was active: type into whatever app is focused now, if any.
        if destination == nil {
            destination = Insertion.capture()
            if let name = destination?.name { targetName = name; Log.insertion.notice("Dictation target at finish: \(name, privacy: .public)") }
        }
        guard destination != nil else {
            phase = .review; message = NotTyped.noField.summary
            return
        }
        guard Insertion.trusted else {
            Insertion.requestPermission()
            phase = .review; message = NotTyped.noAccessibility.summary
            return
        }
        let session = token
        await Insertion.waitForModifierRelease()
        guard token == session else { return }
        do {
            let before = Insertion.fieldLength()
            try Insertion.insert(transcript, into: destination)
            let landed = await Insertion.landed(before: before)
            guard token == session else { return }
            if landed == false || (landed == nil && Insertion.secureInputOn) {
                Log.insertion.error("Paste not confirmed (landed: \(String(describing: landed), privacy: .public))")
                phase = .review; message = (Insertion.secureInputOn ? NotTyped.secureInput : .notLanded).summary
                return
            }
            phase = .delivered; message = ""
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                if token == session && phase == .delivered { cancel() }
            }
        } catch {
            guard token == session else { return }
            Log.insertion.error("Insertion refused: \(error.localizedDescription, privacy: .public)")
            phase = .recovery; message = FriendlyError.message(error.localizedDescription); showHUD?()
        }
    }
    func preview(_ state: Phase) {
        guard !active || isPreview else { return }
        cancel()
        isPreview = true
        targetName = "Notes"
        startedAt = Date().addingTimeInterval(-12)
        audioLevel = state == .listening ? 0.65 : 0
        switch state {
        case .listening: transcript = "Let’s move the design review to Thursday at ten and"; volatileTail = " and"
        case .finishing, .review, .recovery: transcript = "Let’s move the design review to Thursday at ten."; volatileTail = ""
        default: transcript = ""; volatileTail = ""
        }
        pauseProgress = state == .listening ? 0.35 : 0
        message = "Preview · Microphone off"
        phase = state
        showHUD?()
    }
    func copyTranscript() {
        Insertion.copy(transcript); copied = true
    }
    /// Menu-bar start/stop: always hands-free.
    func toggle() {
        guard !notesActive else { return }
        active ? finish() : begin()
    }
    /// Starts or stops Wisp Notes. Only one thing records at a time, so any dictation in progress ends first.
    func toggleNotes() {
        if active { cancel() }
        notetaker.toggle(languages: languages, microphoneUID: microphoneUID)
    }
    /// Notes from a recording made elsewhere. Like a meeting, it ends any dictation first.
    func importRecording(_ url: URL) {
        if active { cancel() }
        Task { await notetaker.importRecording(url, languages: languages) }
    }
    /// The file picker, from the menu bar or the Home page.
    func chooseRecording() {
        guard notetaker.canImport() else { return }
        if let url = RecordingImport.choose() { importRecording(url) }
    }
    private func reset() {
        token = UUID(); startTask?.cancel(); watchdog?.cancel(); endpointer?.cancel(); speech.cancel()
        isPreview = false; expanded = false; audioLevel = 0; startedAt = nil; copied = false; pauseProgress = 0
        transcript = ""; volatileTail = ""; recognizerReadyAt = nil; detectorReporting = false; noiseGate = NoiseGate()
        committing = false; finishRequested = false; sessionEntry = nil; lastInserted = nil; unplaced = []; permissionAsked = false; sentencesInserted = 0; justInserted = false; justRemoved = false; receipt = nil; languageHintShown = false; needsTarget = false; sentenceStart = nil
    }
    /// Ends whatever is happening and rests in the idle pill (or hides completely after a preview).
    func cancel() {
        let wasPreview = isPreview
        reset()
        holdStart = nil; held = false
        phase = .ready; message = idleMessage
        if wasPreview { hideIdle() } else { showIdle() }
    }
    /// Shows the resting pill for a couple of minutes so the next session is one keypress away.
    func showIdle() {
        idleVisible = true
        showHUD?()
        idleTimer?.cancel()
        idleTimer = Task {
            try? await Task.sleep(for: .seconds(Self.idleLinger))
            guard !Task.isCancelled, phase == .ready else { return }
            hideIdle()
        }
    }
    func hideIdle() {
        idleTimer?.cancel()
        idleVisible = false
        if phase == .ready && !notesActive { hideHUD?() }
    }
    func recover(_ error: String) {
        Log.app.error("Recovered from failure: \(error, privacy: .public)")
        token = UUID(); watchdog?.cancel(); endpointer?.cancel(); speech.cancel()
        held = false; holdStart = nil; pauseProgress = 0; volatileTail = ""; committing = false; finishRequested = false; justInserted = false
        phase = .recovery; message = FriendlyError.message(error); showHUD?()
    }
    #if DEBUG
    /// Set by visual snapshot runs, which load synthetic data that must never reach state.json.
    var persistenceDisabled = false
    #endif
    /// An unreadable state.json is moved aside, never overwritten, so the person's dictionary and history can be recovered.
    private func loadSaved() {
        guard let data = try? Data(contentsOf: path) else { return }
        do { saved = try JSONDecoder().decode(SavedState.self, from: data) }
        catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let aside = path.deletingLastPathComponent().appendingPathComponent("state.unreadable-\(stamp).json")
            do { try FileManager.default.moveItem(at: path, to: aside) }
            catch { readOnly = true }   // Couldn't move it: don't write over it either.
            Log.app.error("state.json unreadable (\(error.localizedDescription, privacy: .public)); kept as \(aside.lastPathComponent, privacy: .public)")
        }
    }
    /// Set when state.json couldn't be read or moved aside; nothing is saved this run rather than lose it.
    private var readOnly = false
    func persist() {
        if readOnly { return }
        #if DEBUG
        if persistenceDisabled { return }
        #endif
        do {
            try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: path, options: .atomic)
        } catch { message = "Could not save local data: \(error.localizedDescription)" }
    }
}
