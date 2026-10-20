import Foundation
import SwiftUI
import FluidAudio
import WispCore

/// The optional Accurate model: NVIDIA Parakeet TDT 0.6B v3, downloaded once from Hugging Face and run on the Neural Engine
/// through FluidAudio. Apple's recognizer still streams the live text and finds the pauses; Parakeet re-reads each finished
/// sentence and `EngineChoice` picks the words. On by default once downloaded. See docs/speech-engine-plan.md.
@MainActor final class AccurateModel: ObservableObject {
    static let shared = AccurateModel()
    enum State: Equatable { case notInstalled, downloading(Double), loading, ready, failed(String) }
    @Published private(set) var state: State = .notInstalled
    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) } }
    static let enabledKey = "accurateModel"
    static let megabytes = 470
    static let sampleRate = 16_000.0
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wisp/Models", isDirectory: true).appendingPathComponent(Repo.parakeetV3.folderName, isDirectory: true)
    }
    static var isInstalled: Bool { AsrModels.modelsExist(at: folder, version: .v3) }
    private var manager: AsrManager?
    private var work: Task<Void, Never>?

    private init() {
        enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        if Self.isInstalled { load() }
    }

    /// Whether dictation should ask Parakeet.
    var isActive: Bool { enabled && state == .ready }

    var detail: String {
        switch state {
        case .notInstalled: return "Fewer mistakes, especially when you talk fast. A one-time \(Self.megabytes) MB download from Hugging Face, then it runs on this Mac."
        case .downloading: return "Downloading from Hugging Face. You can keep using Wisp."
        case .loading: return "Getting ready…"
        case .ready: return enabled ? "On. Used for English and 24 European languages; other languages use Apple’s model."
                                    : "Off. Wisp uses Apple’s speech model only."
        case .failed(let reason): return reason
        }
    }

    func download() {
        guard work == nil, !Self.isInstalled else { return }
        state = .downloading(0)
        let parent = Self.folder.deletingLastPathComponent()
        work = Task {
            do {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                try await ModelHub.download(.parakeetV3, to: parent, variant: ParakeetEncoderPrecision.int8.rawValue) { progress in
                    // File bytes fill the first half of FluidAudio's range; the second half is compiling, which this skips.
                    let fraction = min(1, max(0, progress.fractionCompleted * 2))
                    Task { @MainActor in
                        if case .downloading(let shown) = AccurateModel.shared.state, fraction > shown { AccurateModel.shared.state = .downloading(fraction) }
                    }
                }
                try Task.checkCancellation()
                // Fetches anything the repository download left out, such as the vocabulary; returns at once otherwise.
                try await AsrModels.download(to: Self.folder, version: .v3)
                try Task.checkCancellation()
                work = nil
                Log.speech.info("Accurate model downloaded")
                load()
            } catch {
                work = nil
                guard !(error is CancellationError) else { return }
                Log.speech.error("Accurate model download failed: \(error.localizedDescription, privacy: .public)")
                state = .failed("The download stopped: \(FriendlyError.message(error.localizedDescription)) Try again.")
            }
        }
    }

    func cancelDownload() {
        work?.cancel(); work = nil
        try? FileManager.default.removeItem(at: Self.folder)
        state = .notInstalled
    }

    /// Removes the model from this Mac. Dictation goes back to Apple's recognizer alone.
    func delete() {
        work?.cancel(); work = nil
        manager = nil
        try? FileManager.default.removeItem(at: Self.folder)
        state = .notInstalled
    }

    private func load() {
        state = .loading
        work = Task {
            do {
                let models = try await AsrModels.load(from: Self.folder, version: .v3)
                let manager = AsrManager()
                try await manager.loadModels(models)
                // The Neural Engine prepares the model on first use; do that now rather than on the first sentence.
                var decoder = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
                _ = try? await manager.transcribe([Float](repeating: 0, count: Int(Self.sampleRate)), decoderState: &decoder)
                self.manager = manager
                state = .ready
                Log.speech.info("Accurate model ready")
            } catch {
                guard !(error is CancellationError) else { return }
                Log.speech.error("Accurate model failed to load: \(error.localizedDescription, privacy: .public)")
                // A damaged download is the likely cause; clear it so Download fetches it fresh.
                try? FileManager.default.removeItem(at: Self.folder)
                state = .failed("The model couldn’t be loaded, so Wisp is using Apple’s model. Download it again to retry.")
            }
            work = nil
        }
    }

    /// Parakeet's reading of mono audio, or nil if the model isn't ready or doesn't answer within `timeout`
    /// (the sentence then keeps Apple's words, so a slow reading never holds up typing).
    func transcribe(_ samples: [Float], sampleRate: Double, timeout: Duration) async -> (text: String, confidence: Double)? {
        guard let manager, state == .ready, !samples.isEmpty else { return nil }
        let job = Task { () -> (text: String, confidence: Double)? in
            var audio = sampleRate == Self.sampleRate ? samples : ((try? AudioConverter().resample(samples, from: sampleRate)) ?? [])
            guard !audio.isEmpty else { return nil }
            let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: Int(Self.sampleRate))
            if audio.count < minimum { audio += [Float](repeating: 0, count: minimum - audio.count) }
            var decoder = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
            guard let result = try? await manager.transcribe(audio, decoderState: &decoder) else { return nil }
            return (result.text.trimmingCharacters(in: .whitespacesAndNewlines), Double(result.confidence))
        }
        let answer = Once<(text: String, confidence: Double)?>()
        return await withCheckedContinuation { continuation in
            answer.continuation = continuation
            Task { answer.resume(await job.value) }
            Task { try? await Task.sleep(for: timeout); answer.resume(nil) }
        }
    }
}

/// Resumes a continuation with whichever answer comes first.
@MainActor private final class Once<Value> {
    var continuation: CheckedContinuation<Value, Never>?
    func resume(_ value: Value) { continuation?.resume(returning: value); continuation = nil }
}

/// The Accurate model's row in Settings: what it does, then download progress or the on/off switch, and Remove.
struct AccurateModelRow: View {
    @ObservedObject var accurate = AccurateModel.shared
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Accurate model").font(.system(size: 12, weight: .medium))
                Text(accurate.detail).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            if accurate.state == .ready {
                Button("Remove") { accurate.delete() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(WispStyle.accent)
                    .help("Delete the \(AccurateModel.megabytes) MB model from this Mac")
            }
            AccurateModelControl(accurate: accurate)
        }.padding(16)
    }
}

/// Download, progress (with cancel) or the on/off switch, shared by Settings and the welcome guide.
struct AccurateModelControl: View {
    @ObservedObject var accurate = AccurateModel.shared
    var body: some View {
        switch accurate.state {
        case .notInstalled: Button("Download") { accurate.download() }.buttonStyle(SoftButtonStyle())
        case .failed: Button("Download again") { accurate.download() }.buttonStyle(SoftButtonStyle())
        case .loading: ProgressView().controlSize(.small)
        case .downloading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress).frame(width: 90).controlSize(.small)
                Text(progress.formatted(.percent.precision(.fractionLength(0)))).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                Button { accurate.cancelDownload() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain).help("Stop the download").accessibilityLabel("Stop the download")
            }
        case .ready: Toggle("Accurate model", isOn: $accurate.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}
