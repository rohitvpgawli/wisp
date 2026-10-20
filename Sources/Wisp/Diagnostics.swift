import AVFoundation
import Foundation

/// Opt-in troubleshooting capture. For each session it saves the audio exactly as the recognizer received it,
/// plus a timestamped log of every recognizer event and every insertion, so a bad dictation can be replayed
/// and compared. Off by default; only the most recent sessions are kept; nothing leaves this Mac.
final class DiagnosticsRecorder: @unchecked Sendable {
    static let defaultsKey = "saveDiagnostics"
    static let keep = 20
    static var enabled: Bool { UserDefaults.standard.bool(forKey: defaultsKey) }
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Wisp/Diagnostics", isDirectory: true)
    }

    let directory: URL
    private let lock = NSLock()
    private let started = Date()
    private var audio: AVAudioFile?
    private var events: FileHandle?

    init?() {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        directory = Self.folder.appendingPathComponent(stamp, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let log = directory.appendingPathComponent("events.jsonl")
            FileManager.default.createFile(atPath: log.path, contents: nil)
            events = try FileHandle(forWritingTo: log)
        } catch {
            Log.app.error("Diagnostics unavailable: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        Self.prune()
    }
    /// Starts the audio file in the recognizer's own format, so a replay hears exactly what the model heard.
    func openAudio(format: AVAudioFormat) {
        lock.lock(); defer { lock.unlock() }
        audio = try? AVAudioFile(forWriting: directory.appendingPathComponent("audio.caf"), settings: format.settings,
                                 commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        record(["event": "audio", "sampleRate": format.sampleRate, "channels": Int(format.channelCount)], locked: true)
    }
    func write(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        try? audio?.write(from: buffer)
    }
    func record(_ fields: [String: Any]) { record(fields, locked: false) }
    private func record(_ fields: [String: Any], locked: Bool) {
        if !locked { lock.lock() }
        defer { if !locked { lock.unlock() } }
        var line = fields
        line["t"] = (Date().timeIntervalSince(started) * 1000).rounded() / 1000
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        events?.write(data); events?.write(Data("\n".utf8))
    }
    /// Ends the recording but keeps the event log open.
    func closeAudio() {
        lock.lock(); defer { lock.unlock() }
        audio = nil   // AVAudioFile finalizes on release.
    }
    func close() {
        lock.lock(); defer { lock.unlock() }
        audio = nil
        try? events?.close(); events = nil
    }
    /// With "Save recordings for troubleshooting" on, keeps what Apple heard live and what the Accurate model read for
    /// each side of a meeting, in `<time>-meeting/transcripts.json`. It outlives the meeting's own folder, which is
    /// deleted once the note is saved. Text only: the audio goes to Notes or is discarded as usual.
    static func keepMeeting(_ sides: [[String: Any]], startedAt: Date) {
        guard enabled else { return }
        let stamp = ISO8601DateFormatter().string(from: startedAt).replacingOccurrences(of: ":", with: "-")
        let directory = folder.appendingPathComponent(stamp + "-meeting", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: ["startedAt": stamp, "sides": sides], options: [.prettyPrinted, .sortedKeys])
            try data.write(to: directory.appendingPathComponent("transcripts.json"))
            prune()
        } catch { Log.app.error("Couldn’t keep the meeting transcripts: \(error.localizedDescription, privacy: .public)") }
    }
    private static func prune() {
        let sessions = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for old in sessions.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(keep) {
            try? FileManager.default.removeItem(at: old)
        }
    }
}
