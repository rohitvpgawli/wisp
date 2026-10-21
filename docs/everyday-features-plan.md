# Everyday features: plan

**Status:** Built, not yet tried live · **Date:** 20 October 2026

Six features seen in Wispr Flow, VoiceInk, Superwhisper, Willow, Aqua Voice and Granola. Each one is rebuilt to Wisp's rules: on-device, rules before AI, nothing changed or saved without the person seeing it.

| # | Feature | Seen in | Wisp version |
|---|---|---|---|
| 1 | Per-app styles | VoiceInk Power Mode, Wispr Styles | Rules per app: Casual drops the closing period in chat apps; Code also lower-cases the first word in terminals |
| 2 | Learns from corrections | Wispr Smart Dictionary, Willow | 8 s and 30 s after a paste, re-read the field; one retyped word that the spell checker doesn't know becomes a dictionary entry marked *learned* |
| 3 | Paste last dictation | common | A third shortcut (⌃⌥V) pastes the last dictation again |
| 4 | Names on screen | Wispr Variable Recognition / File Tagging, Aqua Deep Context | In editors and terminals, identifiers read from the window (Accessibility) are joined from spoken words: "notes widget dot swift" → `NotesWidget.swift`. Nothing leaves the Mac |
| 5 | Command mode | Wispr, Superwhisper | A fourth shortcut (⌃⌥R): select text, say "make this friendlier"; Foundation Models rewrites it; the notch shows it for review; Insert replaces the selection |
| 6 | Note styles and *Catch me up* | Granola templates, Recipes and Chat | A notes style (1:1, standup, sales, interview, lecture) adds guidance to `NotesWriter`; during a meeting *Catch me up* summarizes the last few minutes in the widget |

## Ownership (no two agents edit the same file)

| Work | Files |
|---|---|
| Agent A: styles and corrections | `Sources/WispCore/AppStyles.swift`, `Sources/WispCore/Corrections.swift`, `Sources/Wisp/AppStylesSettings.swift`, `Sources/Wisp/FieldReader.swift`, `Tests/WispCoreTests/AppStylesTests.swift`, `Tests/WispCoreTests/CorrectionsTests.swift` |
| Agent B: names on screen | `Sources/WispCore/ScreenTerms.swift`, `Sources/Wisp/ScreenVocabulary.swift`, `Tests/WispCoreTests/ScreenTermsTests.swift` |
| Agent C: command mode | `Sources/WispCore/CommandMode.swift`, `Sources/Wisp/Rewriter.swift`, `Tests/WispCoreTests/CommandModeTests.swift` |
| Agent D: notes | `Sources/WispCore/NoteTemplates.swift`, `Tests/WispCoreTests/NoteTemplatesTests.swift`, `Sources/Wisp/Notetaker.swift`, `Sources/Wisp/NotesWidget.swift`, the `NotetakerSettings` struct in `Sources/Wisp/MainView.swift` |
| Integration (lead) | `Model.swift`, `Insertion.swift`, `Hotkeys.swift`, `App.swift`, the rest of `MainView.swift`, `scripts/test-core.swift`, `CLAUDE.md` |

Each agent writes its `scripts/test-core.swift` checks into `.build/agent-checks/<agent>.swift` (plain `check(name, actual, expected)` lines). The lead merges them, since that file is shared.

Already in place for agents to use: `Insertion.Destination.bundleID`, `Replacement.learned`, `Model.appStyles` / `Model.style(for:)` / `Model.learnCorrections` / `Model.screenNames`.

## Interfaces

### Agent A

```swift
// WispCore/AppStyles.swift
public enum AppStyle: String, Codable, CaseIterable, Sendable {
    case standard, casual, code
    public var name: String      // "Standard", "Casual", "Code"
    public var detail: String    // one short sentence for Settings
}
public enum AppStyles {
    public static func defaultStyle(forBundleID id: String) -> AppStyle
    /// Editors and terminals, where names on screen are matched (feature 4).
    public static func isCodeApp(_ id: String) -> Bool
    /// The sentence shaped for the style, and whether a closing period was dropped (so the next sentence in the same
    /// field can put it back: "Sounds good" + "See you at 3" → "Sounds good. See you at 3").
    public static func shape(_ text: String, style: AppStyle) -> (text: String, droppedPeriod: Bool)
}

// WispCore/Corrections.swift
public enum Corrections {
    /// The one word the person retyped in a sentence Wisp inserted, as a dictionary entry (`learned: true`), or nil.
    public static func learned(inserted: String, field: String, isWord: (String) -> Bool) -> Replacement?
}

// Wisp/FieldReader.swift
@MainActor enum FieldReader {
    /// The destination field's whole text, or nil (no element, secure field, unreadable, over 50,000 characters).
    static func text(of destination: Insertion.Destination) -> String?
}

// Wisp/AppStylesSettings.swift
struct AppStylesSettings: View { @ObservedObject var model: Model }   // rows for Settings → YOUR WORDS
```

### Agent B

```swift
// WispCore/ScreenTerms.swift
public enum ScreenTerms {
    /// Identifier-like names in on-screen text (camelCase, PascalCase, snake_case, kebab-case, file names), most frequent first.
    public static func extract(_ texts: [String], limit: Int = 300) -> [String]
    /// The words of a name: "NotesWidget.swift" → ["notes", "widget"], "HTTPServer" → ["http", "server"].
    public static func parts(of name: String) -> [String]
    /// Joins spoken words that spell an on-screen name.
    public static func apply(_ text: String, terms: [String]) -> String
}

// Wisp/ScreenVocabulary.swift
enum ScreenVocabulary {
    /// Text of the app's focused window, bounded so a large editor can't stall Wisp.
    nonisolated static func visibleText(pid: pid_t) -> [String]
    /// `ScreenTerms.extract(visibleText(pid:))`, off the main thread.
    static func terms(pid: pid_t) async -> [String]
}
```

### Agent C

```swift
// WispCore/CommandMode.swift
public enum CommandMode {
    public static let instructions: String
    public static func prompt(selection: String, instruction: String) -> String
    /// The rewrite to paste, or nil when the reply is unusable.
    public static func accept(reply: String, selection: String) -> String?
}

// Wisp/Rewriter.swift
@MainActor final class Rewriter {
    var isAvailable: Bool { get }
    func prewarm()
    /// Nil when unavailable, unsupported language, too slow (12 s) or rejected by `CommandMode.accept`.
    func rewrite(_ selection: String, instruction: String, locale: String) async -> String?
    /// The selected text in the destination's field, or nil when nothing is selected or it can't be read.
    static func selectedText(in destination: Insertion.Destination) -> String?
}
```

### Agent D

```swift
// WispCore/NoteTemplates.swift
public enum NoteTemplate: String, CaseIterable, Codable, Sendable {
    case general, oneOnOne, standup, sales, interview, lecture
    public var name: String
    /// Extra lines for the notes writer; nil for general. Never changes the reply format `MeetingNotes.parse` reads.
    public var guidance: String?
}
public enum CatchUp {
    /// The last `words` words of a live transcript, as whole lines.
    public static func recent(_ transcript: [String], words: Int = 900) -> [String]
    /// Up to 4 bullet points from the model's reply.
    public static func parse(_ reply: String) -> [String]
}
```

`Notetaker` gets `template: NoteTemplate` (UserDefaults `notesTemplate`), passes its guidance to `NotesWriter.write(..., guidance:)`, and gets `catchUp()` with `@Published catchUpPoints: [String]?` / `catchingUp: Bool`, shown in the notes widget while recording.

## Integration (lead)

- `Model.insertSentence`: shape by `style(for: target.bundleID)`; remember a dropped period and put it back before the next sentence in the same field.
- `Model.process`: when `screenNames` and `AppStyles.isCodeApp`, apply `ScreenTerms` (fetched when the destination is captured), then pass the terms to `Vocabulary.correct`.
- After each landed paste: check `Corrections.learned` at 8 s and 30 s; add new terms to `saved.dictionary`; mark them in the Dictionary tab with Undo.
- `HotkeyAction.pasteLast = 3` (⌃⌥V) and `.command = 4` (⌃⌥R), with recorders in Settings and menu items.
- Command mode is a one-utterance session (not continuous) that ends in review with the rewrite; Insert pastes over the selection.

## Verify

`./scripts/test-core.sh`, `./scripts/test-xctest.sh`, `swift build`, `./scripts/build-app.sh`, then dictate into Slack, Terminal and Cursor, retype a word in TextEdit, and run Catch me up during a short call.
