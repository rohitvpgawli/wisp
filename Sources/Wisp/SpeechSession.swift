import Foundation
import AVFoundation
import Speech
import AudioToolbox
import WispCore

/// A finished sentence and the language whose recognizer produced it.
struct Sentence {
    var text: String
    var locale: String
    /// The recognizer's confidence in this sentence, when it reported one.
    var confidence: Double?
}

/// One recognizer's view of the session. With two languages, two lanes listen to the same audio.
@MainActor private final class Lane {
    let locale: String
    var committed = ""
    var provisional = ""
    /// Characters of `committed` already handed out as earlier sentences.
    var cutoff = 0
    /// Confidence of finalized text in the current sentence, and of the volatile tail.
    var finals: [(confidence: Double, characters: Int)] = []
    var live: (confidence: Double, characters: Int)?
    init(locale: String) { self.locale = locale }
    var current: String { String(committed.dropFirst(cutoff)) }
    var confidence: Double? { Languages.mean(finals + (live.map { [$0] } ?? [])) }
    func advance() { cutoff = committed.count; finals = []; live = nil }
}

/// One dictation. The microphone opens first and audio is buffered while Apple's model loads,
/// so nothing said right after the shortcut is lost.
@MainActor final class SpeechSession {
    private var capture: AudioCapture?
    private var bridge: AudioBridge?
    private var analyzer: SpeechAnalyzer?
    private var setupTask: Task<Void, Error>?
    private var resultTasks: [Task<Void, Error>] = []
    private var lanes: [Lane] = []
    /// The session's audio, kept only while the Accurate model is on, so it can re-read each sentence.
    private var tape: SampleTape?
    /// Audio seconds where the last final result ended, and where the previous sentence's audio was cut.
    private var heardUntil = 0.0
    private var cut = 0.0
    /// Audio seconds where the current sentence's first final words began (any lane), so Parakeet skips the silence
    /// or background before them: given 3.7 s of room noise first, it once wrote 11 words for "Yeah, she's so cool, no?".
    private var firstHeard: Double?
    /// How much audio before Apple's first words Parakeet still gets, for a soft first syllable.
    static let leadIn = 0.3
    /// The cancelled analyzer's shutdown, which the next session waits for.
    private var teardown: Task<Void, Never>?
    /// Created at launch with the app's model, which is when the Accurate model should start loading.
    init() { _ = AccurateModel.shared }
    /// The lane shown live; switches only when another language is clearly more confident.
    private var leader = 0
    private var generation = UUID()
    /// Below this, a final result of a word or two is treated as noise rather than speech.
    static let noiseConfidence = 0.4
    private(set) var isDownloadingAssets = false
    /// Present only when "Save recordings for troubleshooting" is on.
    private var diagnostics: DiagnosticsRecorder?
    /// The log of a finished session, kept open so the app can record what it did with the last sentence.
    /// The next start or cancel closes it.
    private var finishedDiagnostics: DiagnosticsRecorder?
    /// Adds a line to the troubleshooting log for this session, if one is being kept.
    func note(_ fields: [String: Any]) { (diagnostics ?? finishedDiagnostics)?.record(fields) }
    var onLevel: ((Double) -> Void)?
    /// Finalized text of the current utterance, then the volatile tail that may still change.
    var onText: ((String, String) -> Void)?
    /// Voice activity from Apple's speech detector.
    var onVoiceActivity: ((Bool) -> Void)?
    /// The recognizer has caught up on buffered audio and is transcribing live.
    var onReady: (() -> Void)?
    var onFailure: ((String) -> Void)?
    var onStatus: ((String) -> Void)?
    /// The input device changed or disappeared mid-dictation (unplugged headset, sleep, route change).
    var onInterrupted: (() -> Void)?

    /// Returns as soon as the microphone is capturing. The recognizer finishes loading in the background.
    /// `locales` are the languages the person speaks (BCP-47); with two, each sentence goes to the more confident one.
    func start(microphoneUID: String, locales: [String]) async throws {
        let token = UUID(); generation = token
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw failure("Microphone access is off. Enable Wisp in System Settings → Privacy & Security → Microphone.") }
        guard token == generation else { throw CancellationError() }
        let capture = AudioCapture()
        self.capture = capture
        if !microphoneUID.isEmpty {
            guard let device = Microphone.available().first(where: { $0.id == microphoneUID }) else { throw failure("Your selected microphone is disconnected. Choose another input in Wisp Settings.") }
            try await capture.select(device.deviceID)
        }
        let native = await capture.inputFormat()
        guard native.sampleRate > 0, native.channelCount > 0 else { throw failure("No usable microphone input. Check your sound input in System Settings.") }
        diagnostics?.close(); finishedDiagnostics?.close(); finishedDiagnostics = nil
        diagnostics = DiagnosticsRecorder.enabled ? DiagnosticsRecorder() : nil
        tape = AccurateModel.shared.isActive ? SampleTape() : nil
        heardUntil = 0; cut = 0; firstHeard = nil
        let bridge = AudioBridge(maxBufferedSeconds: 90, diagnostics: diagnostics, tape: tape) { [weak self] level in
            Task { @MainActor in
                guard self?.generation == token else { return }
                self?.onLevel?(level)
            }
        }
        self.bridge = bridge
        lanes = []; leader = 0
        try await capture.start(format: native, bridge: bridge) { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                Log.speech.notice("Audio configuration changed during dictation")
                self.onInterrupted?()
            }
        }
        guard token == generation else { await capture.stop(); throw CancellationError() }
        setupTask = Task {
            do { try await prepareRecognizer(token: token, bridge: bridge, native: native, requested: locales) }
            catch {
                if generation == token, !(error is CancellationError) {
                    Log.speech.error("Recognizer setup failed: \(error.localizedDescription, privacy: .public)")
                    onFailure?(error.localizedDescription)
                }
                throw error
            }
        }
    }

    private func prepareRecognizer(token: UUID, bridge: AudioBridge, native: AVAudioFormat, requested: [String]) async throws {
        guard SpeechTranscriber.isAvailable else { throw failure("Apple’s on-device speech recognition is unavailable on this Mac.") }
        let locales = await SpeechAssets.locales(for: requested)
        guard !locales.isEmpty else { throw failure("None of your chosen languages is available for on-device dictation. Pick another in Wisp Settings.") }
        await SpeechAssets.reserve(locales)
        // The speech service refuses a new analyzer ("RecogRejected") while the last one is still shutting down,
        // e.g. a command started right after a push-to-talk press. The microphone is already buffering, so waiting loses nothing.
        await teardown?.value
        guard token == generation else { throw CancellationError() }
        // Voice activity detection drives auto-stop. If it can't be prepared, dictation still works on text and level alone.
        do { try await prepare(token: token, bridge: bridge, native: native, locales: locales, detect: true) }
        catch is CancellationError { throw CancellationError() }
        catch {
            Log.speech.notice("Speech detector unavailable, continuing without it: \(error.localizedDescription, privacy: .public)")
            resultTasks.forEach { $0.cancel() }; resultTasks = []
            if let analyzer { await analyzer.cancelAndFinishNow() }
            analyzer = nil
            guard token == generation else { throw CancellationError() }
            try await prepare(token: token, bridge: bridge, native: native, locales: locales, detect: false)
        }
    }

    private func prepare(token: UUID, bridge: AudioBridge, native: AVAudioFormat, locales: [Locale], detect: Bool) async throws {
        let transcribers = locales.map(SpeechAssets.transcriber)
        let detector = detect ? SpeechAssets.detector() : nil
        var modules: [any SpeechModule] = transcribers
        if let detector { modules.insert(detector, at: 0) }
        if let download = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            isDownloadingAssets = true
            let names = locales.map { Locale.current.localizedString(forLanguageCode: $0.language.languageCode?.identifier ?? "") ?? $0.identifier }
            onStatus?("Downloading Apple’s speech model for \(names.joined(separator: " and ")). This happens once.")
            defer { isDownloadingAssets = false }
            try await download.downloadAndInstall()
        }
        guard token == generation else { throw CancellationError() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules, considering: native),
              let converter = AVAudioConverter(from: native, to: format) else { throw failure("No usable microphone input. Check your sound input in System Settings.") }
        let analyzer = SpeechAnalyzer(modules: modules)
        try await analyzer.prepareToAnalyze(in: format)
        diagnostics?.openAudio(format: format)
        diagnostics?.record(["event": "config", "locales": locales.map { $0.identifier(.bcp47) }, "detector": detect, "inputRate": native.sampleRate, "inputChannels": Int(native.channelCount)])
        guard token == generation else { await analyzer.cancelAndFinishNow(); throw CancellationError() }
        self.analyzer = analyzer
        lanes = locales.map { Lane(locale: $0.identifier(.bcp47)) }
        leader = 0
        resultTasks = zip(transcribers, lanes).map { transcriber, lane in
            Task {
                for try await result in transcriber.results {
                    guard generation == token else { return }
                    let text = String(result.text.characters)
                    let confidence = Self.confidence(result.text)
                    diagnostics?.record(["event": "text", "locale": lane.locale, "final": result.isFinal, "text": text, "confidence": confidence ?? -1,
                                         "start": result.range.start.seconds, "duration": result.range.duration.seconds])
                    // A word or two at very low confidence is noise heard as speech (".2", a cough); leave it out.
                    if result.isFinal { heardUntil = max(heardUntil, result.range.end.seconds) }
                    if result.isFinal, !(confidence.map { $0 < Self.noiseConfidence } == true && Usage.wordCount(text) <= 2),
                       Usage.wordCount(text) > 0, result.range.start.seconds >= cut {
                        firstHeard = min(firstHeard ?? .infinity, result.range.start.seconds)
                    }
                    if result.isFinal, let confidence, confidence < Self.noiseConfidence, Usage.wordCount(text) <= 2 {
                        diagnostics?.record(["event": "dropped", "locale": lane.locale, "text": text, "confidence": confidence])
                        lane.provisional = ""; lane.live = nil
                        publish()
                        continue
                    }
                    if result.isFinal {
                        lane.committed += text; lane.provisional = ""; lane.live = nil
                        if let confidence, !text.isEmpty { lane.finals.append((confidence, text.count)) }
                    } else {
                        lane.provisional = text
                        lane.live = confidence.map { ($0, text.count) }
                    }
                    publish()
                }
            }
        }
        if let detector {
            resultTasks.append(Task {
                for try await result in detector.results {
                    guard generation == token else { return }
                    diagnostics?.record(["event": "vad", "speech": result.speechDetected, "start": result.range.start.seconds, "duration": result.range.duration.seconds])
                    onVoiceActivity?(result.speechDetected)
                }
            })
        }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: stream)
        guard token == generation else { throw CancellationError() }
        // Hands the buffered audio to the analyzer, then streams live.
        let buffered = bridge.activate(converter: converter, format: format, continuation: continuation)
        onReady?()
        Log.speech.info("Recognizer ready for \(self.lanes.map(\.locale).joined(separator: "+"), privacy: .public) at \(format.sampleRate, privacy: .public) Hz, detector: \(detect, privacy: .public), caught up \(buffered, format: .fixed(precision: 2), privacy: .public)s of audio")
    }

    /// Shows the most confident language's view of the current sentence.
    private func publish() {
        guard !lanes.isEmpty else { return }
        leader = Languages.leader(confidences: lanes.map(\.confidence), current: leader)
        onText?(lanes[leader].current, lanes[leader].provisional)
    }
    private var pending: Bool { lanes.contains { !$0.provisional.isEmpty } }

    /// Ends the current utterance without stopping: finalizes what has been heard and returns it.
    /// The microphone and recognizer keep running for the next sentence.
    func commitUtterance() async throws -> Sentence {
        let session = generation
        try await setupTask?.value
        guard session == generation, let analyzer else { throw CancellationError() }
        // Let the recognizers close the sentence on their own first: forcing a cut mid-phrase produces
        // leftover marks (",..") at the start of the next sentence and can clip the last word.
        for _ in 0..<35 where pending { try await Task.sleep(for: .milliseconds(20)) }
        diagnostics?.record(["event": "commit", "forced": pending, "pending": lanes.map(\.provisional)])
        if pending {
            try await analyzer.finalize(through: nil)
            // finalize() returns before the final results are consumed; wait briefly for them to arrive.
            for _ in 0..<25 where pending { try await Task.sleep(for: .milliseconds(20)) }
        }
        guard session == generation else { throw CancellationError() }
        let sentence = choose(includingVolatile: false)
        lanes.forEach { $0.advance() }
        publish()
        // Cut just past Apple's last final words: that's inside the pause, while a commit can come after the next words began.
        let end = tape.map { heardUntil > cut ? min($0.seconds, heardUntil + 0.4) : $0.seconds } ?? 0
        let refined = await refine(sentence, until: end)
        guard session == generation else { throw CancellationError() }
        return refined
    }

    /// Stops listening and returns the final utterance.
    func finish() async throws -> Sentence {
        let session = generation
        let activeCapture = capture
        capture = nil
        await activeCapture?.stop()
        // Waits for the model if it is still loading; buffered audio is flushed on activation.
        try await setupTask?.value
        guard session == generation else { throw CancellationError() }
        bridge?.close(); bridge = nil
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        // A language lane the speech service refused shouldn't cost the words another lane heard.
        var refused: Error?
        for task in resultTasks {
            do { try await task.value } catch is CancellationError { throw CancellationError() } catch {
                Log.speech.error("A recognizer stopped early: \(error.localizedDescription, privacy: .public)")
                refused = refused ?? error
            }
        }
        guard session == generation else { throw CancellationError() }
        if let refused, lanes.allSatisfy({ ($0.current + $0.provisional).trimmingCharacters(in: .whitespaces).isEmpty }) { throw refused }
        analyzer = nil; resultTasks = []; setupTask = nil
        let sentence = await refine(choose(includingVolatile: true), until: tape?.seconds ?? 0)
        guard session == generation else { throw CancellationError() }
        tape = nil
        diagnostics?.closeAudio(); finishedDiagnostics = diagnostics; diagnostics = nil
        return sentence
    }
    /// With the Accurate model on, Parakeet re-reads the sentence's audio (from the previous cut to `end`) and
    /// `EngineChoice` decides whose words to use. Apple's words stand when Parakeet is off, slow, unsure or unsupported.
    private func refine(_ sentence: Sentence, until end: Double) async -> Sentence {
        guard let tape else { return sentence }
        // Start just before Apple's first words: Parakeet turns leading silence or background into words.
        let start = firstHeard.map { max(cut, $0 - Self.leadIn) } ?? cut
        let audio = tape.take(from: start, to: end)
        cut = max(cut, end); firstHeard = nil
        guard AccurateModel.shared.isActive, EngineChoice.supports(locale: sentence.locale) else { return sentence }
        let seconds = Double(audio.count) / tape.rate
        let started = Date()
        let reading = await AccurateModel.shared.transcribe(audio, sampleRate: tape.rate, timeout: .milliseconds(400 + Int(seconds * 30)))
        let choice = EngineChoice.pick(apple: sentence.text, accurate: reading?.text, confidence: reading?.confidence ?? 0)
        note(["event": "accurate", "apple": sentence.text, "accurate": reading?.text ?? NSNull(), "confidence": reading?.confidence ?? -1,
              "seconds": (seconds * 100).rounded() / 100, "ms": Int(Date().timeIntervalSince(started) * 1000), "used": choice.source.rawValue])
        var refined = sentence
        refined.text = choice.text
        return refined
    }
    /// The most confident language's version of the current sentence.
    private func choose(includingVolatile: Bool) -> Sentence {
        guard !lanes.isEmpty else { return Sentence(text: "", locale: "") }
        let index = Languages.bestIndex(lanes.map(\.confidence)) ?? leader
        let lane = lanes[index]
        let sentence = Sentence(text: lane.current + (includingVolatile ? lane.provisional : ""), locale: lane.locale, confidence: lane.confidence)
        diagnostics?.record(["event": "sentence", "text": sentence.text, "locale": sentence.locale,
                             "candidates": lanes.map { ["locale": $0.locale, "text": $0.current, "confidence": $0.confidence ?? -1] }])
        return sentence
    }
    func cancel() {
        diagnostics?.record(["event": "cancel"])
        diagnostics?.close(); diagnostics = nil
        finishedDiagnostics?.close(); finishedDiagnostics = nil
        generation = UUID()
        tape = nil
        if let capture { Task { await capture.stop() } }
        capture = nil
        bridge?.close(); bridge = nil
        setupTask?.cancel(); setupTask = nil
        resultTasks.forEach { $0.cancel() }; resultTasks = []
        if let analyzer {
            let previous = teardown
            teardown = Task { await previous?.value; await analyzer.cancelAndFinishNow() }
        }
        analyzer = nil
        isDownloadingAssets = false
    }
    /// Character-weighted mean of the recognizer's per-run confidence, when it reports one.
    private static func confidence(_ text: AttributedString) -> Double? {
        Languages.mean(text.runs.compactMap { run in
            run.transcriptionConfidence.map { ($0, text[run.range].characters.count) }
        })
    }
    private func failure(_ message: String) -> NSError { NSError(domain: "Wisp", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

/// Receives microphone buffers on the audio thread. Until the analyzer is ready, buffers are queued.
private final class AudioBridge: @unchecked Sendable {
    private let lock = NSLock()
    private let maxBufferedSeconds: Double
    private let onLevel: @Sendable (Double) -> Void
    private var lastLevelTime = Date.distantPast
    private var pending: [AVAudioPCMBuffer] = []
    private var pendingSeconds = 0.0
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var closed = false
    private let diagnostics: DiagnosticsRecorder?
    private let tape: SampleTape?
    init(maxBufferedSeconds: Double, diagnostics: DiagnosticsRecorder?, tape: SampleTape?, onLevel: @escaping @Sendable (Double) -> Void) {
        self.maxBufferedSeconds = maxBufferedSeconds; self.diagnostics = diagnostics; self.tape = tape; self.onLevel = onLevel
    }
    func accept(_ source: AVAudioPCMBuffer) {
        meter(source)
        lock.lock(); defer { lock.unlock() }
        guard !closed else { return }
        if continuation != nil { convertAndYield(source); return }
        // The tap reuses its buffer, so keep a copy.
        guard let copy = Self.copy(source) else { return }
        pending.append(copy)
        pendingSeconds += Double(copy.frameLength) / copy.format.sampleRate
        while pendingSeconds > maxBufferedSeconds, let first = pending.first {
            pending.removeFirst(); pendingSeconds -= Double(first.frameLength) / first.format.sampleRate
        }
    }
    /// Returns how many seconds of queued audio were handed over.
    @discardableResult func activate(converter: AVAudioConverter, format: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) -> Double {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { continuation.finish(); return 0 }
        self.converter = converter; self.format = format; self.continuation = continuation
        let caughtUp = pendingSeconds
        for buffer in pending { convertAndYield(buffer) }
        pending = []; pendingSeconds = 0
        return caughtUp
    }
    func close() {
        lock.lock(); defer { lock.unlock() }
        closed = true
        continuation?.finish(); continuation = nil
        pending = []
    }
    private func convertAndYield(_ source: AVAudioPCMBuffer) {
        guard let converter, let format, let continuation else { return }
        let capacity = AVAudioFrameCount(Double(source.frameLength) * format.sampleRate / source.format.sampleRate) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, state in
            if supplied { state.pointee = .noDataNow; return nil }
            supplied = true; state.pointee = .haveData; return source
        }
        guard status != .error else {
            diagnostics?.record(["event": "conversionError", "frames": Int(source.frameLength), "error": error?.localizedDescription ?? "unknown"])
            return
        }
        guard output.frameLength > 0 else { return }
        diagnostics?.write(output)
        tape?.append(output)
        continuation.yield(AnalyzerInput(buffer: output))
    }
    private func meter(_ source: AVAudioPCMBuffer) {
        guard Date().timeIntervalSince(lastLevelTime) > 0.05, let samples = source.floatChannelData?[0], source.frameLength > 0 else { return }
        lastLevelTime = Date()
        var sum: Float = 0
        for index in 0..<Int(source.frameLength) { sum += samples[index] * samples[index] }
        let rms = sqrt(Double(sum) / Double(source.frameLength))
        // -55 dBFS → 0, -10 dBFS → 1
        onLevel(min(1, max(0, (20 * log10(max(rms, 0.00001)) + 55) / 45)))
    }
    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        copy.frameLength = buffer.frameLength
        let source = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffer.audioBufferList))
        let target = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (from, to) in zip(source, target) {
            guard let src = from.mData, let dst = to.mData else { return nil }
            memcpy(dst, src, Int(min(from.mDataByteSize, to.mDataByteSize)))
        }
        return copy
    }
}

/// The session's audio exactly as the analyzer heard it, as mono floats, so the Accurate model reads the same timeline
/// that Apple's result ranges refer to. Audio before the last cut is let go.
private final class SampleTape: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    /// Samples already let go, before `samples[0]`.
    private var released = 0
    private var sampleRate = 16_000.0
    var rate: Double { lock.lock(); defer { lock.unlock() }; return sampleRate }
    var seconds: Double { lock.lock(); defer { lock.unlock() }; return Double(released + samples.count) / sampleRate }
    func append(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        lock.lock(); defer { lock.unlock() }
        sampleRate = buffer.format.sampleRate
        if let floats = buffer.floatChannelData?[0] {
            samples.append(contentsOf: UnsafeBufferPointer(start: floats, count: frames))
        } else if let ints = buffer.int16ChannelData?[0] {
            samples.append(contentsOf: UnsafeBufferPointer(start: ints, count: frames).map { Float($0) / 32_768 })
        }
    }
    /// The audio from `start` to `end` seconds. Everything before `end` is let go.
    func take(from start: Double, to end: Double) -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let from = max(0, Int(start * sampleRate) - released), to = min(samples.count, max(0, Int(end * sampleRate) - released))
        let piece = from < to ? Array(samples[from..<to]) : []
        samples.removeFirst(to); released += to
        return piece
    }
}

// Audio hardware may block while opening. Keep it off the UI actor.
private actor AudioCapture {
    private let engine = AVAudioEngine()
    private var tapped = false
    private var observer: NSObjectProtocol?
    func select(_ device: UInt32) throws {
        var id = device
        guard let unit = engine.inputNode.audioUnit,
              AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<UInt32>.size)) == noErr else {
            throw NSError(domain: "Wisp", code: 4, userInfo: [NSLocalizedDescriptionKey: "Could not open the selected microphone."])
        }
    }
    func inputFormat() -> AVAudioFormat { engine.inputNode.outputFormat(forBus: 0) }
    func start(format: AVAudioFormat, bridge: AudioBridge, onConfigurationChange: @escaping @Sendable () -> Void) throws {
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in bridge.accept(buffer) }
        tapped = true
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in onConfigurationChange() }
        try engine.start()
    }
    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
        engine.stop()
        if tapped { engine.inputNode.removeTap(onBus: 0); tapped = false }
    }
}

/// Apple's speech models for the chosen languages. Shared by `SpeechSession` and onboarding, so both check the same modules.
@MainActor enum SpeechAssets {
    enum State: Equatable { case checking, ready, needsDownload, downloading(Double), unsupported, failed(String) }
    /// The chosen languages that Apple transcribes on this Mac, at most two, without duplicates.
    static func locales(for requested: [String]) async -> [Locale] {
        var locales: [Locale] = []
        for id in (requested.isEmpty ? ["en-US"] : requested).prefix(Languages.maxSelected) {
            if let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)),
               !locales.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) { locales.append(locale) }
        }
        return locales
    }
    static func transcriber(_ locale: Locale) -> SpeechTranscriber {
        let preset = SpeechTranscriber.Preset.progressiveTranscription
        return SpeechTranscriber(locale: locale, transcriptionOptions: preset.transcriptionOptions, reportingOptions: preset.reportingOptions,
                                 attributeOptions: preset.attributeOptions.union([.transcriptionConfidence]))
    }
    static func detector() -> SpeechDetector { SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: true) }
    static func reserve(_ locales: [Locale]) async {
        let reserved = await AssetInventory.reservedLocales
        for locale in locales where !reserved.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) {
            do { _ = try await AssetInventory.reserve(locale: locale) } catch { Log.speech.error("Locale reservation failed: \(error.localizedDescription, privacy: .public)") }
        }
    }
    private static func modules(_ locales: [Locale]) -> [any SpeechModule] { [detector()] + locales.map(transcriber) }
    static func state(for languages: [String]) async -> State {
        guard SpeechTranscriber.isAvailable else { return .unsupported }
        let locales = await locales(for: languages)
        guard !locales.isEmpty else { return .unsupported }
        switch await AssetInventory.status(forModules: modules(locales)) {
        case .installed: return .ready
        case .downloading: return .downloading(0)
        case .supported: return .needsDownload
        default: return .unsupported
        }
    }
    /// Downloads whatever is missing, reporting progress from 0 to 1. Returns at once when everything is installed.
    static func install(_ languages: [String], progress: @escaping (Double) -> Void) async throws {
        let locales = await locales(for: languages)
        await reserve(locales)
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: modules(locales)) else { return }
        let watcher = Task { @MainActor in
            while !Task.isCancelled { progress(request.progress.fractionCompleted); try? await Task.sleep(for: .milliseconds(200)) }
        }
        defer { watcher.cancel() }
        try await request.downloadAndInstall()
    }
}
