import AppKit
import AVFoundation
import WispCore

/// Meeting notes kept in Wisp: one folder per meeting in `Application Support/Wisp/Notes/<yyyy-MM-dd HH.mm.ss>/`, holding
/// `note.json` and the recording. Saving moves the meeting's folder here from `Meetings/`, so the audio is never copied twice.
@MainActor final class NotesLibrary: ObservableObject {
    static let shared = NotesLibrary()
    /// A `var` only so snapshots can point it at a scratch folder.
    static var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Wisp/Notes")
    @Published private(set) var notes: [SavedNote] = []
    /// The note the Notes tab shows open; set by "Open note" in the widget.
    @Published var selected: String?
    /// Snapshots: never read or write the real folder.
    var persistenceDisabled = false

    private init() { load() }

    func load() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-WispSnapshot") }) { persistenceDisabled = true; return }
        #endif
        let folders = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        notes = NoteLibrary.sorted(folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("note.json")) else { return nil }
            do { return try decoder.decode(SavedNote.self, from: data) }
            catch { Log.speech.error("Couldn’t read the note in \(folder.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)"); return nil }
        })
    }

    /// Moves a reviewed meeting (its folder in `Meetings/`, with the recording) into the library.
    func add(_ draft: Notetaker.Draft, from meeting: URL) throws -> SavedNote {
        let target = Self.folder.appendingPathComponent(draft.folder)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: meeting.path) {
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            try FileManager.default.moveItem(at: meeting, to: target)
        } else {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        }
        try? FileManager.default.removeItem(at: target.appendingPathComponent("draft.json"))
        let audio = draft.audio.filter { FileManager.default.fileExists(atPath: target.appendingPathComponent($0).path) }
        let note = SavedNote(id: draft.folder, title: draft.title, startedAt: draft.startedAt, duration: draft.duration,
                             source: draft.source ?? NoteLibrary.desktop, document: draft.document, audio: audio, savedAt: Date())
        try write(note)
        notes = NoteLibrary.sorted(notes.filter { $0.id != note.id } + [note])
        return note
    }

    /// Saves an edit (title or text).
    func update(_ note: SavedNote) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }), notes[index] != note else { return }
        notes[index] = note
        try? write(note)
    }

    /// Moves the note and its recording to the Trash, so a mistake can be undone from Finder.
    func delete(_ id: String) {
        notes.removeAll { $0.id == id }
        if selected == id { selected = nil }
        guard !persistenceDisabled else { return }
        let url = Self.folder.appendingPathComponent(id)
        if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) == nil { try? FileManager.default.removeItem(at: url) }
    }

    func audioURL(_ note: SavedNote) -> URL? {
        note.audio.first.map { Self.folder.appendingPathComponent(note.id).appendingPathComponent($0) }
    }

    func revealRecording(_ note: SavedNote) {
        if let url = audioURL(note), FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        else { NSWorkspace.shared.open(Self.folder.appendingPathComponent(note.id)) }
    }

    /// A copy in Apple Notes, with the recording attached; the note stays in Wisp too.
    func sendToAppleNotes(_ note: SavedNote, folder: String) async throws -> String {
        let html = MeetingNotes.html(title: note.title, subtitle: Self.metadata(note.startedAt, note.duration, note.source) + " · Wisp", document: note.document)
        let files = note.audio.map { Self.folder.appendingPathComponent(note.id).appendingPathComponent($0) }
        return try await AppleNotes.save(html: html, folder: folder, attachments: files).id
    }

    static func copy(_ note: SavedNote) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(note.title + "\n" + metadata(note.startedAt, note.duration, note.source) + "\n\n" + note.document, forType: .string)
    }

    /// "Tue, Nov 25 at 5:51 PM · 32 min · Google Meet"
    static func metadata(_ date: Date, _ duration: TimeInterval, _ source: String) -> String {
        "\(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())) at \(date.formatted(date: .omitted, time: .shortened)) · \(Notetaker.durationLabel(duration)) · \(source)"
    }

    /// An SF Symbol for the source.
    static func symbol(_ source: String) -> String {
        switch source {
        case NoteLibrary.desktop: return "desktopcomputer"
        case NoteLibrary.imported: return "waveform"
        case "FaceTime": return "video.fill"
        case "Slack", "Discord", "WhatsApp", "Signal", "Telegram": return "bubble.left.and.bubble.right.fill"
        default: return "video.fill"
        }
    }

    private func write(_ note: SavedNote) throws {
        guard !persistenceDisabled else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(note).write(to: Self.folder.appendingPathComponent(note.id).appendingPathComponent("note.json"), options: .atomic)
    }

    #if DEBUG
    func preview(_ notes: [SavedNote]) { persistenceDisabled = true; self.notes = NoteLibrary.sorted(notes) }
    #endif
}

/// Plays a note's recording in the Notes tab.
@MainActor final class NotePlayer: ObservableObject {
    @Published private(set) var playing = false
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var length: TimeInterval = 0
    private var player: AVAudioPlayer?
    private var url: URL?
    private var timer: Timer?

    func load(_ url: URL?) {
        guard url != self.url else { return }
        stop()
        self.url = url
        player = url.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        length = player?.duration ?? 0
        position = 0
    }

    var available: Bool { player != nil }

    func toggle() {
        guard let player else { return }
        if player.isPlaying { player.pause(); playing = false; timer?.invalidate(); return }
        player.play(); playing = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let player = self.player else { return }
                self.position = player.currentTime
                if !player.isPlaying { self.playing = false; self.timer?.invalidate() }
            }
        }
    }

    func seek(_ time: TimeInterval) { player?.currentTime = time; position = time }

    func stop() {
        player?.stop(); playing = false; timer?.invalidate(); timer = nil
    }
}

extension CallWatch {
    /// The call going on right now, if a call app or a browser showing a meeting page is using the microphone:
    /// "Zoom", "Google Meet". Reads window titles through Accessibility, so call it off the main thread.
    nonisolated static func currentCall() -> String? {
        let apps = appsUsingMicrophone().values.sorted { !$0.browser && $1.browser }
        for app in apps {
            if !app.browser { return app.name }
            if let titles = windowTitles(of: app.id), let call = CallApps.call(app: app, titles: titles) { return call }
        }
        return nil
    }
}
