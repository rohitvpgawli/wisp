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
    enum DictationMode { case handsFree, pushToTalk, continuous }
    /// Command mode keeps its tap-or-hold shortcut.
    private static let commandHoldThreshold: TimeInterval = 0.5
    /// Hands-free dictation is dismissed if nothing is heard for this long after the recognizer is ready.
    static let noSpeechTimeout: TimeInterval = 8
    /// A hands-free session ends quietly after this long without speech once something has been inserted.
    static let sessionIdleTimeout: TimeInterval = 20
    /// Upper bound for one session, as a safety net for a forgotten open microphone.
    static let sessionLimit: TimeInterval = 15 * 60
    /// After a session, or when the pointer reaches the notch, the resting pill shows this long, then tucks away.
    static let idleLinger: TimeInterval = 60
    @Published var expanded = false
    @Published var isPreview = false
    @Published var audioLevel: Double = 0
    @Published var startedAt: Date?
    @Published var targetName = "your app"
    @Published var copied = false
    /// True while the shortcut is physically held (push-to-talk). Auto-stop waits until it is released.
    @Published var held = false
    @Published private(set) var dictationMode: DictationMode = .handsFree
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
    /// The resting pill's wings folded behind the camera: they unfold when it appears and fold away before it hides.
    /// True while hidden at rest; a session or a meeting clears it, so the pill settles straight to its resting width after.
    @Published var folded = true
    /// The resting pill's wings tucked behind the camera while the pointer is in the menu bar, so they never cover its items.
    @Published var tucked = false
    /// Asks the Wisp window to switch to a tab, e.g. from the menu bar's Settings… item.
    @Published var requestedTab: String?
    private var idleTimer: Task<Void, Never>?
    @Published var saved = SavedState()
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
    /// Leave the last dictation on the clipboard instead of putting the earlier clipboard back, so ⌘V pastes it again.
    @Published var copyLast = UserDefaults.standard.object(forKey: "copyLast") as? Bool ?? true { didSet { UserDefaults.standard.set(copyLast, forKey: "copyLast") } }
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
    /// Per-app formatting chosen by the person, keyed by bundle ID. Apps not listed use `AppStyles.defaultStyle`.
    @Published var appStyles: [String: AppStyle] = Model.loadAppStyles() {
        didSet { if let data = try? JSONEncoder().encode(appStyles) { UserDefaults.standard.set(data, forKey: "appStyles") } }
    }
    func style(for bundleID: String?) -> AppStyle {
        guard let bundleID else { return .standard }
        return appStyles[bundleID] ?? AppStyles.defaultStyle(forBundleID: bundleID)
    }
    private static func loadAppStyles() -> [String: AppStyle] {
        guard let data = UserDefaults.standard.data(forKey: "appStyles"), let stored = try? JSONDecoder().decode([String: AppStyle].self, from: data) else { return [:] }
        return stored
    }
    /// Adds a word to the dictionary when the person retypes one Wisp got wrong.
    @Published var learnCorrections = UserDefaults.standard.object(forKey: "learnCorrections") as? Bool ?? true { didSet { UserDefaults.standard.set(learnCorrections, forKey: "learnCorrections") } }
    /// In code editors and terminals, spells names shown on screen ("notes widget" → NotesWidget).
    @Published var screenNames = UserDefaults.standard.object(forKey: "screenNames") as? Bool ?? true { didSet { UserDefaults.standard.set(screenNames, forKey: "screenNames") } }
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
    /// Meeting notes, started from the bottom launcher or the menu bar.
    let notetaker = Notetaker()
    /// Wisp Notes is starting or recording.
    @Published private(set) var notesActive = false
    private var subscriptions = Set<AnyCancellable>()
    private let speech = SpeechSession()
    private let smartCleanup = SmartCleanup()
    private let rewriter = Rewriter()
    /// Command mode: the text selected when the shortcut was pressed, and its field. The spoken words are the instruction.
    /// `selection` is nil when the app doesn't expose it through Accessibility; it is copied with ⌘C once the instruction is said.
    private var command: (selection: String?, destination: Insertion.Destination)?
    private var pendingCommand: (selection: String?, destination: Insertion.Destination)?
    /// True during a command-mode session, for the notch's wording.
    @Published private(set) var isCommand = false
    /// The notch is showing a one-line note (nothing to copy), e.g. "Select some text first".
    @Published private(set) var isNotice = false
    /// The style dropped the last sentence's closing period; the next sentence in the same field puts it back.
    private var droppedPeriod = false
    /// Identifiers read from the code editor or terminal being dictated into (`ScreenTerms`).
    private var screenTerms: [String] = []
    /// This session's text so far, left on the clipboard after each paste when `copyLast` is on.
    private var sessionText = ""
    /// A word just learned from a correction, shown in the Dictionary tab until dismissed.
    @Published var recentlyLearned: Replacement?
    private var destination: Insertion.Destination?
    private var token = UUID()
    private var pendingStop = false
    private var commandHoldStart: Date?
    /// Tracks the physical key so auto-repeat presses while holding aren't read as "press again to finish".
    private var commandKeyDown = false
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
    var voiceGlowLevel: Double {
        guard phase == .listening else { return 0 }
        if isPreview { return audioLevel }
        return min(1, max(0, (audioLevel - noiseGate.floor - 0.15) / 0.35))
    }
    /// Review and copy-only modes handle one dictation at a time; otherwise a pause inserts the sentence and listening continues.
    var smartCleanupAvailable: Bool { smartCleanup.isAvailable }
    var continuous: Bool { !reviewFirst && !copyOnly && command == nil }
    /// Whether the notch should show its lower panel.
    var showsBody: Bool {
        if isPreview { return [.listening, .finishing, .review, .recovery].contains(phase) }
        if expanded || [.review, .recovery].contains(phase) { return true }
        if phase == .delivered { return receipt != nil || !message.isEmpty }
        return [.listening, .finishing].contains(phase) && !(transcript.isEmpty && message.isEmpty && receipt == nil)
    }

    init() {
        notetaker.onImport = { [weak self] in self?.importRecording($0) }
        notetaker.onStartFromCall = { [weak self] in self?.toggleNotes() }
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
        // Music and Spotify pause while Wisp listens, and resume after (Settings → Pause music while you speak).
        $phase.map { [.preparing, .listening].contains($0) }.removeDuplicates().dropFirst()
            .sink { listening in if listening { MediaPause.shared.hold("dictation") } else { MediaPause.shared.release("dictation") } }
            .store(in: &subscriptions)
        // While Wisp Notes records, the notch shows only that (a red waveform) and dictation stays off.
        notetaker.$state.map { state -> Bool in
            switch state { case .starting, .recording: return true; default: return false }
        }
        .removeDuplicates().dropFirst()
        .sink { [weak self] active in
            guard let self else { return }
            notesActive = active
            if active { MediaPause.shared.hold("notes") } else { MediaPause.shared.release("notes") }
            if active {
                if self.active { cancel() }
                idleTimer?.cancel(); idleVisible = false; folded = false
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
                loadScreenTerms(destination)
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
    var idleMessage: String { "Hold \(Hotkeys.pushToTalkKey) to dictate." }

    // MARK: Shortcut

    func startPushToTalk() {
        begin(mode: .pushToTalk)
    }

    func releasePushToTalk() {
        guard dictationMode == .pushToTalk, held else { return }
        finish()
    }

    /// A key went down while Fn was held to talk (Fn + Delete, Fn + arrows): Fn was a modifier, not dictation.
    /// Drop the session if nothing has been said yet; once words exist, the release still inserts them.
    func keyWhileTalking() {
        guard dictationMode == .pushToTalk, held, !isPreview, transcript.isEmpty, volatileTail.isEmpty else { return }
        Log.app.info("Fn used with another key; cancelling the push-to-talk session")
        cancel()
    }

    func toggleContinuous() {
        guard !notesActive else { return }
        if active && !isPreview {
            if dictationMode == .pushToTalk && held && !pendingStop {
                // Fn was held before O. Keep the microphone and the words already captured.
                dictationMode = .continuous
                held = false
            } else {
                finish()
            }
        } else {
            begin(mode: .continuous)
        }
    }

    // MARK: Dictation

    func begin(mode: DictationMode = .handsFree) {
        guard !active || isPreview, !notesActive else { return }
        idleTimer?.cancel(); idleVisible = false; folded = false
        let command = pendingCommand; pendingCommand = nil
        // A new press always starts fresh, dismissing any result still on screen.
        if phase != .ready || isPreview { reset() }
        dictationMode = mode
        held = mode == .pushToTalk || command != nil
        self.command = command; isCommand = command != nil
        // No Foundation Models prewarm here: loading it while the speech model starts competes for the Neural Engine,
        // and the speech service then refuses the session ("RecogRejected", logged as "Unexpected pending ane model
        // initialization"; seen on every Fn + R on 2026-11-29). Each model warms itself again after it's used.
        destination = command?.destination ?? Insertion.capture()
        targetName = destination?.name ?? Self.noTarget
        Log.insertion.notice("Dictation target at start: \(self.destination?.name ?? "none (Wisp was active)", privacy: .public)")
        phase = .preparing; message = command == nil ? "" : "Say how to change the selected text."; pendingStop = false
        if command == nil { loadScreenTerms(destination) }
        // The first sentence, like every later one, goes wherever the person is when they start saying it,
        // so switching tabs after pressing the shortcut doesn't strand it. A rewrite stays with its selection.
        needsTarget = command == nil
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
    /// Inserts at pauses and ends idle hands-free sessions.
    private func startEndpointing(_ session: UUID) {
        endpointer = Task {
            while !Task.isCancelled, token == session, phase == .listening {
                try? await Task.sleep(for: .milliseconds(50))
                guard token == session, phase == .listening else { return }
                if isPreview || committing { continue }
                let quiet = sentencesInserted > 0 || !unplaced.isEmpty ? Self.sessionIdleTimeout : Self.noSpeechTimeout
                // Mid-sentence, sound counts as still talking; between sentences, only new words do.
                let manual = dictationMode == .continuous
                switch Endpointing.decide(now: Date(), lastEvidence: transcript.isEmpty ? lastWords : lastEvidence, hasText: !transcript.isEmpty, recognizerReadyAt: recognizerReadyAt,
                                          held: held || (manual && !continuous), pause: pauseDuration, noSpeechTimeout: manual ? .infinity : quiet) {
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
        if noiseGate.isSpeech(level) && !detectorReporting { lastEvidence = Date() }
        audioLevel = level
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
            loadScreenTerms(destination)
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
        // A period the app's style dropped from the last sentence comes back before the next one: "Sounds good. See you".
        var piece = Segmenting.piece(after: lastInserted?.text, next: sameField && droppedPeriod ? "." + text : text, sameField: sameField)
        let shaped = AppStyles.shape(piece, style: style(for: target.bundleID))
        piece = shaped.text
        // First sentence in this field: space it from text already there ("…on Thursday." + "Mike, check…").
        if !sameField, !piece.isEmpty { piece = Joining.lead(before: Insertion.characterBeforeCursor(in: target), next: piece) + piece }
        speech.note(["event": "insert", "processed": text, "piece": piece, "app": target.name])
        guard !piece.isEmpty else { return }
        await Insertion.waitForModifierRelease()
        guard token == session else { throw CancellationError() }
        let before = Insertion.fieldState()
        do { try Insertion.insert(piece, into: target) }
        catch {
            // Refused (another tab, field or app by now, or a password field): keep the sentence to copy and keep listening.
            // The next sentence goes wherever the person is then.
            Log.insertion.error("Insertion refused: \(error.localizedDescription, privacy: .public)")
            let code = (error as NSError).code
            keepForCopy(text, why: code == Insertion.secureCode ? .secureField : code == Insertion.movedCode ? .moved : .notLanded, spoken: spoken, session: session)
            return
        }
        // A paste the field provably didn't take is kept to copy. Secure Keyboard Entry was tested and doesn't block it.
        guard await Insertion.landed(before: before) != false else {
            guard token == session else { throw CancellationError() }
            Log.insertion.error("Paste didn't land in \(target.name, privacy: .public)")
            keepForCopy(text, why: .notLanded, spoken: spoken, session: session); return
        }
        guard token == session else { throw CancellationError() }
        lastInserted = (piece, target); droppedPeriod = shaped.droppedPeriod
        sentencesInserted += 1
        if learnCorrections { watchForCorrection(piece, in: target) }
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
        // In a code editor or terminal, spoken words that spell a name on screen are joined: "notes widget" → NotesWidget.
        let named = screenTerms.isEmpty ? tech : ScreenTerms.apply(tech, terms: screenTerms)
        return Vocabulary.correct(named, terms: saved.dictionary.map(\.written) + TechVocabulary.terms + screenTerms, isWord: Self.isDictionaryWord)
    }
    /// Reads identifiers from the editor or terminal being dictated into, in the background. Other apps get none.
    private func loadScreenTerms(_ target: Insertion.Destination?) {
        screenTerms = []
        guard screenNames, cleanup, let target, let id = target.bundleID, AppStyles.isCodeApp(id), Insertion.trusted else { return }
        let session = token
        Task {
            let terms = await ScreenVocabulary.terms(pid: target.pid)
            guard token == session else { return }
            screenTerms = terms
            Log.insertion.info("Names on screen in \(target.name, privacy: .public): \(terms.count, privacy: .public)")
        }
    }
    /// Re-reads the field 8, 30 and 90 seconds after a paste. One word the person retyped into a name becomes a dictionary word.
    /// Only the learned word is kept; the field's text is compared and dropped.
    private func watchForCorrection(_ piece: String, in target: Insertion.Destination) {
        let inserted = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target.element != nil, Usage.wordCount(inserted) >= 3 else { return }
        Task {
            for wait in [8.0, 22.0, 60.0] {
                try? await Task.sleep(for: .seconds(wait))
                guard learnCorrections, let field = FieldReader.text(of: target) else { return }
                if let entry = Corrections.learned(inserted: inserted, field: field, isWord: Self.isDictionaryWord) { learn(entry); return }
            }
        }
    }
    private func learn(_ entry: Replacement) {
        let known = saved.dictionary.contains { $0.spoken.caseInsensitiveCompare(entry.spoken) == .orderedSame || $0.written == entry.written }
        guard !known else { return }
        saved.dictionary.append(entry); persist()
        recentlyLearned = entry
        Log.app.notice("Learned a dictionary word from a correction")
        if active { show("Learned “\(entry.written)” from your correction.", session: token) }
    }
    /// Takes back a learned word (the Dictionary tab's Undo).
    func forget(_ entry: Replacement) {
        saved.dictionary.removeAll { $0.id == entry.id }; persist()
        if recentlyLearned?.id == entry.id { recentlyLearned = nil }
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
        let trimmedPiece = piece.trimmingCharacters(in: .whitespaces)
        if sessionText.hasSuffix(trimmedPiece) { sessionText = String(sessionText.dropLast(trimmedPiece.count)).trimmingCharacters(in: .whitespaces); keepOnClipboard() }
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
    /// The whole dictation so far becomes the clipboard (after the paste in flight), so ⌘V pastes it again.
    private func keepOnClipboard() {
        guard copyLast, TextProcessor.hasWords(sessionText) else { return }
        Insertion.leaveOnClipboard(sessionText)
    }
    private func record(_ text: String, app: String) {
        sessionText += Segmenting.piece(after: sessionText.isEmpty ? nil : sessionText, next: text, sameField: true)
        keepOnClipboard()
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
                speech.note(["event": "raw", "text": raw, "locale": sentence.locale, "final": true])
                guard token == session, phase == .finishing else { return }
                watchdog?.cancel()
                if let command { await rewrite(command.selection, instruction: raw, locale: sentence.locale, session: session); return }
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
        case noField, noAccessibility, notLanded, moved, secureField
        /// Shown while listening continues.
        var note: String {
            switch self {
            case .moved: return "You moved on before Wisp could type that. It kept it for you to copy."
            case .secureField: return "Wisp doesn’t type into password fields. It kept this for you to copy."
            case .noField: return "No text field in focus. Wisp will keep this for you to copy."
            case .noAccessibility: return "Accessibility is off, so Wisp can’t type. It’ll keep your words to copy."
            case .notLanded: return "That sentence didn’t land. Wisp kept it for you to copy."
            }
        }
        /// Shown under the text when the session ends.
        var summary: String {
            switch self {
            case .noField: return "No text field was in focus, so there was nowhere to type. Copy your text below."
            case .noAccessibility: return "Turn on Wisp in System Settings → Privacy & Security → Accessibility so it can type. Copy your text below."
            case .notLanded: return "The app didn’t take the text. Copy it below and paste it yourself."
            case .moved: return "You switched tabs, fields or apps before Wisp could type. Copy your text below."
            case .secureField: return "Wisp doesn’t type into password fields. Copy your text below."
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
        // A rewrite replaces the selection exactly as reviewed; dictation follows the app's style.
        let text = command != nil ? transcript : AppStyles.shape(transcript, style: style(for: destination?.bundleID)).text
        do {
            let before = Insertion.fieldState()
            try Insertion.insert(text, into: destination)
            let landed = await Insertion.landed(before: before)
            guard token == session else { return }
            if landed == false {
                Log.insertion.error("Paste didn't land")
                phase = .review; message = NotTyped.notLanded.summary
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
    // MARK: Command mode and paste last

    /// Command mode's shortcut: with text selected, starts listening for an instruction ("make this friendlier").
    func commandPress() {
        guard !commandKeyDown, !notesActive else { return }
        commandKeyDown = true
        // Fn held a moment before R has already opened push-to-talk. With nothing said yet, that session becomes the command:
        // ending it and starting another right away is what made the speech service refuse ("busy").
        let heldEmpty = active && command == nil && dictationMode == .pushToTalk && held && transcript.isEmpty && volatileTail.isEmpty
        if active && !heldEmpty { finish(); return }
        // A refusal also ends the push-to-talk session it would have taken over: Fn's release no longer reaches it.
        func refuse(_ text: String) { if heldEmpty { cancel() }; note(text) }
        guard Insertion.trusted else { Insertion.requestPermission(); refuse("Turn on Accessibility for Wisp so command mode can read your selection."); return }
        guard let target = Insertion.capture() else {
            refuse("Select some text first, then press \(Hotkeys.commandLabel) and say how to change it."); return
        }
        // Chrome pages, Electron apps and others don't report the selection; it's copied after the instruction instead.
        let selection = Rewriter.selectedText(in: target)
        guard rewriter.isAvailable else { refuse("Command mode needs Apple Intelligence, which isn’t available on this Mac right now."); return }
        if heldEmpty {
            command = (selection, target); isCommand = true
            dictationMode = .handsFree; held = true
            destination = target; targetName = target.name; needsTarget = false; screenTerms = []
            message = "Say how to change the selected text."
            lastEvidence = Date(); lastWords = Date()
        } else {
            pendingCommand = (selection, target)
            begin()
        }
        commandHoldStart = Date()
    }
    func commandRelease() {
        commandKeyDown = false
        guard let start = commandHoldStart else { return }
        commandHoldStart = nil; held = false
        guard active else { return }
        if Date().timeIntervalSince(start) >= Self.commandHoldThreshold { finish() }
        else { lastEvidence = Date(); lastWords = Date() }
    }
    /// The rewrite ends in review, so nothing replaces the selection until Insert.
    private func rewrite(_ known: String?, instruction: String, locale: String, session: UUID) async {
        guard TextProcessor.hasWords(instruction) else { cancel(); return }
        var selection = known
        if selection == nil {
            await Insertion.waitForModifierRelease()
            guard token == session else { return }
            selection = await Insertion.copySelection()
            guard token == session, phase == .finishing else { return }
        }
        guard let selection else {
            cancel(); note("Select some text first, then press \(Hotkeys.commandLabel) and say how to change it."); return
        }
        message = "Rewriting…"
        speech.note(["event": "command", "instruction": instruction])
        let result = await rewriter.rewrite(selection, instruction: Segmenting.tidy(instruction), locale: locale)
        guard token == session, phase == .finishing else { return }
        guard let result else { transcript = Segmenting.tidy(instruction); recover("Wisp couldn’t rewrite that. Try saying it another way."); return }
        transcript = result; volatileTail = ""
        phase = .review; message = "“\(Segmenting.tidy(instruction))” · Insert replaces your selection."
    }
    /// A short note in the notch while nothing is being recorded.
    private func note(_ text: String) {
        guard !active else { return }
        reset()
        isNotice = true; transcript = text
        phase = .recovery; message = ""
        showHUD?()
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
        command = nil; isCommand = false; isNotice = false; droppedPeriod = false; screenTerms = []; sessionText = ""
        dictationMode = .handsFree; commandHoldStart = nil; held = false
    }
    /// Ends whatever is happening and rests in the idle pill (or hides completely after a preview).
    func cancel() {
        let wasPreview = isPreview
        reset()
        phase = .ready; message = idleMessage
        if wasPreview { hideIdle() } else { showIdle() }
    }
    /// Shows the resting pill for a minute so it's clear Wisp is there; hovering the notch brings it back.
    func showIdle() {
        idleVisible = true
        showHUD?()
        idleTimer?.cancel()
        // Coming back from hidden (or mid-fold), the wings start behind the camera and spring out once the window is up.
        if folded {
            Task { try? await Task.sleep(for: .milliseconds(40)); if self.idleVisible { self.folded = false } }
        }
        idleTimer = Task {
            try? await Task.sleep(for: .seconds(Self.idleLinger))
            guard !Task.isCancelled, phase == .ready else { return }
            hideIdle()
        }
    }
    /// Folds the wings back behind the camera, then removes the window. Hovering the notch mid-fold brings them back out.
    func hideIdle() {
        idleTimer?.cancel()
        guard idleVisible, phase == .ready, !notesActive else {
            idleVisible = false
            if phase == .ready && !notesActive { hideHUD?() }
            return
        }
        folded = true
        idleTimer = Task {
            try? await Task.sleep(for: .seconds(Self.foldDuration))
            guard !Task.isCancelled, phase == .ready else { return }
            idleVisible = false
            if !notesActive { hideHUD?() }
        }
    }
    /// How long the wings take to fold away before the window goes.
    static let foldDuration: TimeInterval = 0.5
    func recover(_ error: String) {
        Log.app.error("Recovered from failure: \(error, privacy: .public)")
        token = UUID(); watchdog?.cancel(); endpointer?.cancel(); speech.cancel()
        held = false; commandHoldStart = nil; pauseProgress = 0; volatileTail = ""; committing = false; finishRequested = false; justInserted = false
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
