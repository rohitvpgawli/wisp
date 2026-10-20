// Transcribes Wisp's Diagnostics recordings with Parakeet so scripts/eval.py can score it beside Apple's recognizer.
//
// Usage: parakeet-eval [--model v2|v3] [--since 2026-10-20] [--diag <folder>] [--out <folder>] [--force]
//
// Each session's audio is cut where Wisp committed a sentence (the "commit" events), and each piece is transcribed
// on its own. That is what Wisp would do with Parakeet in the app: Apple still finds the pauses, Parakeet writes
// the sentence. Results go to <out>/<model>/<session>.json and are reused unless --force.
import FluidAudio
import Foundation

struct Segment: Codable { var start: Double; var end: Double; var text: String; var confidence: Float; var milliseconds: Int }
struct Output: Codable { var session: String; var model: String; var duration: Double; var cancelled: Bool; var segments: [Segment] }

func value(_ flag: String) -> String? {
    let args = CommandLine.arguments
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}

let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
let modelName = value("--model") ?? "v3"
let version: AsrModelVersion
switch modelName {
case "v2": version = .v2
case "v3": version = .v3
default: FileHandle.standardError.write(Data("Unknown model \(modelName); use v2 or v3.\n".utf8)); exit(2)
}
let diag = URL(fileURLWithPath: value("--diag") ?? support.appendingPathComponent("Wisp/Diagnostics").path)
let out = URL(fileURLWithPath: value("--out") ?? ".build/parakeet-eval").appendingPathComponent(modelName)
let since = value("--since") ?? ""
let force = CommandLine.arguments.contains("--force")
// The same place the app will keep downloaded models, so they're fetched once.
let modelFolder = support.appendingPathComponent("Wisp/Models/parakeet-tdt-0.6b-\(modelName)")

/// Audio seconds at which Wisp cut a sentence, and whether the session was cancelled.
/// A commit is logged up to 0.7 s after the pause, when the next sentence may have begun, so the cut goes just past
/// the end of the last final result instead: that's audio time, inside the pause.
func cuts(_ events: URL) -> (times: [Double], cancelled: Bool) {
    guard let text = try? String(contentsOf: events, encoding: .utf8) else { return ([], false) }
    var times: [Double] = [], cancelled = false, heardUntil = 0.0
    for line in text.split(separator: "\n") {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let event = object["event"] as? String else { continue }
        if event == "text", object["final"] as? Bool == true, let start = object["start"] as? Double, let length = object["duration"] as? Double {
            heardUntil = max(heardUntil, start + length)
        }
        if event == "commit", let t = object["t"] as? Double { times.append(heardUntil > 0 ? min(t, heardUntil + 0.4) : t) }
        if event == "cancel" { cancelled = true }
    }
    return (times, cancelled)
}

let sessions = ((try? FileManager.default.contentsOfDirectory(atPath: diag.path)) ?? [])
    .filter { $0 > since && FileManager.default.fileExists(atPath: diag.appendingPathComponent("\($0)/audio.caf").path) }
    .sorted()
let pending = sessions.filter { force || !FileManager.default.fileExists(atPath: out.appendingPathComponent("\($0).json").path) }
guard !pending.isEmpty else { print("Parakeet \(modelName): \(sessions.count) sessions already transcribed in \(out.path)"); exit(0) }

print("Parakeet \(modelName): loading (the first run downloads about 470 MB to \(modelFolder.path))…")
let models = try await AsrModels.downloadAndLoad(to: modelFolder, version: version)
let manager = AsrManager()
try await manager.loadModels(models)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let rate = 16_000
let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: rate)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]

for session in pending {
    let folder = diag.appendingPathComponent(session)
    let samples: [Float]
    do { samples = try AudioConverter().resampleAudioFile(folder.appendingPathComponent("audio.caf")) } catch {
        print("  \(session): unreadable audio (\(error.localizedDescription))"); continue
    }
    let duration = Double(samples.count) / Double(rate)
    let (times, cancelled) = cuts(folder.appendingPathComponent("events.jsonl"))
    let bounds = [0] + times.filter { $0 > 0 && $0 < duration } + [duration]
    var segments: [Segment] = []
    for (start, end) in zip(bounds, bounds.dropFirst()) where end > start {
        var piece = Array(samples[Int(start * Double(rate))..<min(samples.count, Int(end * Double(rate)))])
        if piece.count < minimum { piece += [Float](repeating: 0, count: minimum - piece.count) }
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let began = Date()
        let result = try await manager.transcribe(piece, decoderState: &state)
        segments.append(Segment(start: start, end: end, text: result.text.trimmingCharacters(in: .whitespacesAndNewlines),
                                confidence: result.confidence, milliseconds: Int(Date().timeIntervalSince(began) * 1000)))
    }
    let output = Output(session: session, model: modelName, duration: duration, cancelled: cancelled, segments: segments)
    try encoder.encode(output).write(to: out.appendingPathComponent("\(session).json"))
    print("  \(session): \(segments.count) piece(s), \(String(format: "%.1f", duration)) s")
}
