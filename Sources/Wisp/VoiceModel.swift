import Foundation
import SwiftUI
import FluidAudio
import WispCore

/// Tells voices apart in a meeting recording, so the other side of a call (or an imported recording) reads as
/// "Speaker 1", "Speaker 2". FluidAudio's offline pipeline: pyannote Community-1 segmentation, WeSpeaker embeddings and
/// VBx clustering, about 22 MB downloaded from Hugging Face when the person turns it on (Settings → Notetaker), then run
/// on this Mac once the meeting ends. Off by default.
@MainActor final class VoiceModel: ObservableObject {
    static let shared = VoiceModel()
    enum State: Equatable { case off, loading, ready, failed(String) }
    @Published private(set) var state: State = .off
    static let enabledKey = "notesTellVoices"
    static let megabytes = 22
    /// FluidAudio keeps each model repository in its own folder under this one, next to the Accurate model.
    static var models: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Wisp/Models", isDirectory: true) }
    static var folder: URL { models.appendingPathComponent(Repo.diarizer.folderName, isDirectory: true) }
    private var manager: OfflineDiarizerManager?
    private var work: Task<Void, Never>?

    private init() {
        if UserDefaults.standard.bool(forKey: Self.enabledKey) { load() }
    }

    var isOn: Bool { state != .off }

    var detail: String {
        switch state {
        case .off: return "Labels each voice on the other side, and in imported recordings, as Speaker 1, Speaker 2. A one-time \(Self.megabytes) MB download from Hugging Face; it runs on this Mac after the meeting. Live meetings need Attach the recording."
        case .loading: return FileManager.default.fileExists(atPath: Self.folder.path) ? "Getting ready…" : "Downloading from Hugging Face…"
        case .ready: return "On. After each meeting, the other side’s voices are told apart as Speaker 1, Speaker 2. One person stays “Others”."
        case .failed(let reason): return reason
        }
    }

    func setOn(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on { load() } else { work?.cancel(); work = nil; manager = nil; state = .off }
    }

    private func load() {
        guard work == nil, manager == nil else { return }
        state = .loading
        work = Task {
            do {
                try FileManager.default.createDirectory(at: Self.models, withIntermediateDirectories: true)
                let models = try await OfflineDiarizerModels.load(from: Self.models)
                try Task.checkCancellation()
                let manager = OfflineDiarizerManager(config: .default)
                manager.initialize(models: models)
                self.manager = manager
                state = .ready
                Log.speech.info("Voice model ready")
            } catch {
                guard !(error is CancellationError) else { return }
                Log.speech.error("Voice model failed to load: \(error.localizedDescription, privacy: .public)")
                // A damaged download is the likely cause; clear it so turning it on again fetches it fresh.
                try? FileManager.default.removeItem(at: Self.folder)
                UserDefaults.standard.set(false, forKey: Self.enabledKey)
                state = .failed("The voice model couldn’t be loaded: \(FriendlyError.message(error.localizedDescription)) Turn it on to try again.")
            }
            work = nil
        }
    }

    /// Who spoke when in a recording, or nil when it's off or the recording can't be read. Waits up to a minute while
    /// the model is still downloading or loading.
    func turns(in file: URL) async -> [Voices.Turn]? {
        let deadline = ContinuousClock.now + .seconds(60)
        while state == .loading, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(200)) }
        guard let manager, state == .ready else { return nil }
        let started = Date()
        do {
            let result = try await manager.process(file)
            let turns = result.segments.map { Voices.Turn(voice: $0.speakerId, start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds)) }
            Log.speech.notice("Voice model found \(Set(turns.map(\.voice)).count, privacy: .public) voices in \(file.lastPathComponent, privacy: .public) in \(String(format: "%.1f", Date().timeIntervalSince(started)), privacy: .public) s")
            return turns
        } catch {
            Log.speech.error("Voice model couldn’t read \(file.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

/// The voice model's row in Settings → Notetaker.
struct VoiceModelRow: View {
    @ObservedObject var voices = VoiceModel.shared
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tell voices apart").font(.system(size: 12, weight: .medium))
                Text(voices.detail).font(.system(size: 10)).foregroundStyle({ if case .failed = voices.state { return Color.orange } else { return Color.secondary } }())
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            if voices.state == .loading { ProgressView().controlSize(.small) }
            Toggle("Tell voices apart", isOn: Binding(get: { voices.isOn }, set: { voices.setOn($0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(16)
    }
}

#if DEBUG
extension VoiceModel {
    /// `-WispVoicesEval <file>`: runs the voice model on a recording (downloading it if needed), prints who spoke when and
    /// the voice each turn's time span gets, then quits. Leaves the person's *Tell voices apart* setting as it was.
    static func eval(_ path: String) {
        let was = UserDefaults.standard.bool(forKey: enabledKey)
        shared.setOn(true)
        Task { @MainActor in
            let started = Date()
            let turns = await shared.turns(in: URL(fileURLWithPath: path))
            UserDefaults.standard.set(was, forKey: enabledKey)
            guard let turns else { print("No result: \(shared.detail)"); exit(1) }
            print(String(format: "%d turns, %d voices, %.1f s (including any download)", turns.count, Set(turns.map(\.voice)).count, Date().timeIntervalSince(started)))
            for turn in turns { print(String(format: "%6.2f–%6.2f  %@", turn.start, turn.end, turn.voice)) }
            exit(0)
        }
    }
}
#endif
