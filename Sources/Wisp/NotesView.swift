import SwiftUI
import AppKit
import WispCore

/// The Notes tab: meeting notes saved in Wisp, newest first, each with its recording.
struct NotesPage: View {
    @ObservedObject var library: NotesLibrary
    @ObservedObject var notetaker: Notetaker
    let start: () -> Void
    @ViewState private var query = ""
    var body: some View {
        if let id = library.selected, let note = library.notes.first(where: { $0.id == id }) {
            NoteDetail(library: library, notetaker: notetaker, note: note).id(note.id)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                pageHeading("Every meeting, kept.", "Notes you save from the notetaker live here with their recording, on this Mac.")
                Spacer(minLength: 12)
                Button { start() } label: { Label(notetaker.isRecording ? "Stop notes" : "Start notes", systemImage: notetaker.isRecording ? "stop.fill" : "waveform") }
                    .buttonStyle(SoftButtonStyle(prominent: true))
                    .disabled(notetaker.state == .writing || notetaker.state == .saving)
            }
            if !library.notes.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.tertiary)
                    TextField("Search notes", text: $query).textFieldStyle(.plain)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }.buttonStyle(.plain).help("Clear") }
                }
                .font(.system(size: 12)).padding(.horizontal, 11).padding(.vertical, 8)
                .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            }
            let shown = NoteLibrary.search(library.notes, query)
            if library.notes.isEmpty {
                QuietEmptyState(icon: "note.text", title: "No meeting notes yet.",
                                detail: notetaker.destination == .wisp ? "Start the notetaker in a meeting, or import a recording.\nAfter you review the notes, Save keeps them here."
                                                                       : "Notes are saved to Apple Notes right now.\nChoose Wisp in Settings → Notetaker to keep them here.")
            } else if shown.isEmpty {
                Text("No notes match “\(query)”.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 30).frame(maxWidth: .infinity)
            }
            VStack(spacing: 10) {
                ForEach(shown) { note in row(note) }
            }
        }
    }

    private func row(_ note: SavedNote) -> some View {
        Button { library.selected = note.id } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: NotesLibrary.symbol(note.source)).font(.system(size: 13, weight: .medium)).foregroundStyle(WispStyle.accent)
                    .frame(width: 34, height: 34).background(WispStyle.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(note.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(NotesLibrary.metadata(note.startedAt, note.duration, note.source)).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                    let preview = NoteLibrary.preview(note.document)
                    if !preview.isEmpty { Text(preview).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2).padding(.top, 2) }
                }
                Spacer(minLength: 8)
                if !note.audio.isEmpty { Image(systemName: "waveform").font(.system(size: 11)).foregroundStyle(.tertiary).help("Has the recording") }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).premiumCard(radius: 13).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One note: when and where at the top left, the title, the recording, then the notes and transcript, read or edited.
struct NoteDetail: View {
    @ObservedObject var library: NotesLibrary
    @ObservedObject var notetaker: Notetaker
    let note: SavedNote
    @StateObject private var player = NotePlayer()
    @ViewState private var title = ""
    @ViewState private var document = ""
    @ViewState private var editing = false
    @ViewState private var confirmDelete = false
    @ViewState private var status: String?
    @ViewState private var sending = false
    @ViewState private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Button { library.selected = nil } label: { Label("All notes", systemImage: "chevron.left").font(.system(size: 11.5, weight: .medium)) }
                    .buttonStyle(.plain).foregroundStyle(WispStyle.accent)
                Spacer()
                actions
            }
            VStack(alignment: .leading, spacing: 10) {
                // Metadata first, top left: when, how long, and where the meeting happened.
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: NotesLibrary.symbol(note.source)).font(.system(size: 9.5, weight: .semibold))
                        Text(note.source).font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(WispStyle.accent).padding(.horizontal, 8).padding(.vertical, 3.5)
                    .background(WispStyle.accent.opacity(0.11), in: Capsule())
                    Text("\(note.startedAt.formatted(.dateTime.weekday(.wide).month(.wide).day().year())) · \(note.startedAt.formatted(date: .omitted, time: .shortened)) · \(Notetaker.durationLabel(note.duration))")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                TextField("Title", text: $title, axis: .vertical)
                    .font(.system(size: 24, weight: .semibold)).textFieldStyle(.plain).lineLimit(1...3)
            }
            if player.available { playerBar }
            if let status {
                Text(status).font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(WispStyle.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
            }
            if editing {
                VStack(alignment: .leading, spacing: 6) {
                    TextEditor(text: $document).font(.system(size: 13)).lineSpacing(4).scrollContentBackground(.hidden)
                        .padding(12).frame(minHeight: 460).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WispStyle.accent.opacity(0.35), lineWidth: 1))
                    Text("Headings, “- ” points and “You:” turns are kept when you’re done.").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
            } else {
                NoteText(document: document).padding(22).frame(maxWidth: .infinity, alignment: .leading).premiumCard(radius: 14)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true; title = note.title; document = note.document
            player.load(library.audioURL(note))
        }
        .onDisappear { player.stop() }
        .onChange(of: title) { _, _ in persist() }
        .onChange(of: document) { _, _ in persist() }
        .confirmationDialog("Delete “\(note.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { player.stop(); library.delete(note.id) }
        } message: { Text(note.audio.isEmpty ? "The note goes to the Trash." : "The note and its recording go to the Trash.") }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button(editing ? "Done" : "Edit") { editing.toggle() }.buttonStyle(SoftButtonStyle(prominent: editing))
            Button { NotesLibrary.copy(current); flash("Copied the note.") } label: { Image(systemName: "doc.on.doc") }.buttonStyle(SoftButtonStyle()).help("Copy the note")
            Menu {
                Button("Send to Apple Notes") { send() }.disabled(sending)
                if !note.audio.isEmpty { Button("Show Recording in Finder") { library.revealRecording(note) } }
                Divider()
                Button("Delete…", role: .destructive) { confirmDelete = true }
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(.horizontal, 10).padding(.vertical, 7)
            .background(WispStyle.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 7)).help("More")
        }
    }

    private var playerBar: some View {
        HStack(spacing: 12) {
            Button { player.toggle() } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(WispStyle.accent, in: Circle())
            }.buttonStyle(.plain).help(player.playing ? "Pause" : "Play the recording")
            Slider(value: Binding(get: { player.position }, set: { player.seek($0) }), in: 0...max(1, player.length)).controlSize(.small)
            Text("\(CapsuleView.clock(player.position)) / \(CapsuleView.clock(player.length))").font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
        }
        .padding(.horizontal, 12).padding(.vertical, 9).premiumCard(radius: 12)
    }

    private var current: SavedNote {
        var note = note
        note.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? note.title : title.trimmingCharacters(in: .whitespacesAndNewlines)
        note.document = document
        return note
    }

    private func persist() { if loaded { library.update(current) } }

    private func send() {
        sending = true
        flash("Sending to Apple Notes…")
        Task {
            do {
                _ = try await library.sendToAppleNotes(current, folder: notetaker.notesFolder)
                flash("Sent to your “\(notetaker.notesFolder)” folder in Apple Notes.")
            } catch { flash(FriendlyError.message(error.localizedDescription)) }
            sending = false
        }
    }

    private func flash(_ text: String) {
        status = text
        Task { try? await Task.sleep(for: .seconds(4)); if status == text { status = nil } }
    }
}

/// A note's text laid out: section headings, bullet points, and transcript turns with the speaker in bold.
struct NoteText: View {
    let document: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(NoteLibrary.blocks(document).enumerated()), id: \.offset) { index, block in
                switch block {
                case .heading(let text):
                    Text(text).font(.system(size: 14, weight: .semibold)).padding(.top, index == 0 ? 0 : 12)
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(WispStyle.accent.opacity(0.7)).frame(width: 4.5, height: 4.5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3.5 }
                        Text(text).font(.system(size: 12.5)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    }
                case .turn(let speaker, let text):
                    (Text(speaker + "  ").font(.system(size: 12, weight: .semibold)).foregroundColor(speaker == MeetingNotes.Speaker.me.rawValue ? WispStyle.accent : .primary)
                     + Text(text).font(.system(size: 12.5)))
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.bottom, 2)
                case .paragraph(let text):
                    Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }
}
