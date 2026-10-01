import Foundation
import AVFoundation
import Speech
import AudioToolbox

/// One dictation. The microphone opens first and audio is buffered while Apple's model loads,
/// so nothing said right after the shortcut is lost.
@MainActor final class SpeechSession {
    private var capture: AudioCapture?
    private var bridge: AudioBridge?
    private var analyzer: SpeechAnalyzer?
    private var setupTask: Task<Void, Error>?
    private var resultTasks: [Task<Void, Error>] = []
    private var committed = ""
    private var provisional = ""
    /// Characters of `committed` already handed out by `commitUtterance()`.
    private var cutoff = 0
    private var current: String { String(committed.dropFirst(cutoff)) }
    private var generation = UUID()
    private(set) var isDownloadingAssets = false
    /// Present only when "Save recordings for troubleshooting" is on.
    private var diagnostics: DiagnosticsRecorder?
    /// Adds a line to the troubleshooting log for this session, if one is being kept.
    func note(_ fields: [String: Any]) { diagnostics?.record(fields) }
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
    func start(microphoneUID: String) async throws {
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
        diagnostics?.close()
        diagnostics = DiagnosticsRecorder.enabled ? DiagnosticsRecorder() : nil
        let bridge = AudioBridge(maxBufferedSeconds: 90, diagnostics: diagnostics) { [weak self] level in
            Task { @MainActor in
                guard self?.generation == token else { return }
                self?.onLevel?(level)
            }
        }
        self.bridge = bridge
        committed = ""; provisional = ""; cutoff = 0
        try await capture.start(format: native, bridge: bridge) { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                Log.speech.notice("Audio configuration changed during dictation")
                self.onInterrupted?()
            }
        }
        guard token == generation else { await capture.stop(); throw CancellationError() }
        setupTask = Task {
            do { try await prepareRecognizer(token: token, bridge: bridge, native: native) }
            catch {
                if generation == token, !(error is CancellationError) {
                    Log.speech.error("Recognizer setup failed: \(error.localizedDescription, privacy: .public)")
                    onFailure?(error.localizedDescription)
                }
                throw error
            }
        }
    }

    private func prepareRecognizer(token: UUID, bridge: AudioBridge, native: AVAudioFormat) async throws {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { throw failure("Apple’s on-device English speech model is unavailable on this Mac.") }
        if !(await AssetInventory.reservedLocales).contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) {
            do { _ = try await AssetInventory.reserve(locale: locale) } catch { Log.speech.error("Locale reservation failed: \(error.localizedDescription, privacy: .public)") }
        }
        // Voice activity detection drives auto-stop. If it can't be prepared, dictation still works on text and level alone.
        do { try await prepare(token: token, bridge: bridge, native: native, locale: locale, detect: true) }
        catch is CancellationError { throw CancellationError() }
        catch {
            Log.speech.notice("Speech detector unavailable, continuing without it: \(error.localizedDescription, privacy: .public)")
            resultTasks.forEach { $0.cancel() }; resultTasks = []
            if let analyzer { await analyzer.cancelAndFinishNow() }
            analyzer = nil
            guard token == generation else { throw CancellationError() }
            try await prepare(token: token, bridge: bridge, native: native, locale: locale, detect: false)
        }
    }

    private func prepare(token: UUID, bridge: AudioBridge, native: AVAudioFormat, locale: Locale, detect: Bool) async throws {
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let detector = detect ? SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: true) : nil
        var modules: [any SpeechModule] = [transcriber]
        if let detector { modules.insert(detector, at: 0) }
        if let download = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            isDownloadingAssets = true
            onStatus?("Downloading Apple’s English speech model. This happens once.")
            defer { isDownloadingAssets = false }
            try await download.downloadAndInstall()
        }
        guard token == generation else { throw CancellationError() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules, considering: native),
              let converter = AVAudioConverter(from: native, to: format) else { throw failure("No usable microphone input. Check your sound input in System Settings.") }
        let analyzer = SpeechAnalyzer(modules: modules)
        try await analyzer.prepareToAnalyze(in: format)
        diagnostics?.openAudio(format: format)
        diagnostics?.record(["event": "config", "locale": locale.identifier, "detector": detect, "inputRate": native.sampleRate, "inputChannels": Int(native.channelCount)])
        guard token == generation else { await analyzer.cancelAndFinishNow(); throw CancellationError() }
        self.analyzer = analyzer
        resultTasks = [Task {
            for try await result in transcriber.results {
                guard generation == token else { return }
                let text = String(result.text.characters)
                diagnostics?.record(["event": "text", "final": result.isFinal, "text": text, "start": result.range.start.seconds, "duration": result.range.duration.seconds])
                if result.isFinal { committed += text; provisional = "" } else { provisional = text }
                onText?(current, provisional)
            }
        }]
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
        Log.speech.info("Recognizer ready at \(format.sampleRate, privacy: .public) Hz, detector: \(detect, privacy: .public), caught up \(buffered, format: .fixed(precision: 2), privacy: .public)s of audio")
    }

    /// Ends the current utterance without stopping: finalizes what has been heard and returns it.
    /// The microphone and recognizer keep running for the next sentence.
    func commitUtterance() async throws -> String {
        let session = generation
        try await setupTask?.value
        guard session == generation, let analyzer else { throw CancellationError() }
        // Let the recognizer close the sentence on its own first: forcing a cut mid-phrase produces
        // leftover marks (",..") at the start of the next sentence and can clip the last word.
        for _ in 0..<35 where !provisional.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        diagnostics?.record(["event": "commit", "forced": !provisional.isEmpty, "pending": provisional])
        if !provisional.isEmpty {
            try await analyzer.finalize(through: nil)
            // finalize() returns before the final results are consumed; wait briefly for them to arrive.
            for _ in 0..<25 where !provisional.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        }
        guard session == generation else { throw CancellationError() }
        let text = current
        diagnostics?.record(["event": "sentence", "text": text])
        cutoff = committed.count
        onText?("", provisional)
        return text
    }

    /// Stops listening and returns the text of the final utterance.
    func finish() async throws -> String {
        let session = generation
        let activeCapture = capture
        capture = nil
        await activeCapture?.stop()
        // Waits for the model if it is still loading; buffered audio is flushed on activation.
        try await setupTask?.value
        guard session == generation else { throw CancellationError() }
        bridge?.close(); bridge = nil
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        for task in resultTasks { try await task.value }
        guard session == generation else { throw CancellationError() }
        analyzer = nil; resultTasks = []; setupTask = nil
        diagnostics?.record(["event": "finish", "text": current + provisional])
        diagnostics?.close(); diagnostics = nil
        return current + provisional
    }
    func cancel() {
        diagnostics?.record(["event": "cancel"])
        diagnostics?.close(); diagnostics = nil
        generation = UUID()
        if let capture { Task { await capture.stop() } }
        capture = nil
        bridge?.close(); bridge = nil
        setupTask?.cancel(); setupTask = nil
        resultTasks.forEach { $0.cancel() }; resultTasks = []
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        isDownloadingAssets = false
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
    init(maxBufferedSeconds: Double, diagnostics: DiagnosticsRecorder?, onLevel: @escaping @Sendable (Double) -> Void) {
        self.maxBufferedSeconds = maxBufferedSeconds; self.diagnostics = diagnostics; self.onLevel = onLevel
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
