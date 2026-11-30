import Foundation
var failures = 0
func check(_ name: String, _ actual: String, _ expected: String) {
    if actual != expected { print("FAIL \(name): \(String(reflecting: actual)) != \(String(reflecting: expected))"); failures += 1 }
    else { print("PASS \(name)") }
}
func process(_ text: String, commands: Bool = true, dictionary: [Replacement] = [], snippets: [Replacement] = []) -> String {
    TextProcessor.process(text, commands: commands, dictionary: dictionary, snippets: snippets)
}
check("Literal command", process("say literally comma now"), "say comma now")
check("Paragraphs", process("Hello comma world new paragraph Next"), "Hello, world\n\nNext")
check("Word boundaries", process("cat concatenate Cat", dictionary: [.init(spoken: "cat", written: "Kit")]), "Kit concatenate Kit")
check("Literal replacement", process("price", dictionary: [.init(spoken: "price", written: "$20\\day")]), "$20\\day")
let snippets = [Replacement(spoken: "my sign off", written: "Thanks,\nRohit")]
check("Exact snippet", process("My sign off.", snippets: snippets), "Thanks,\nRohit")
check("No partial snippet", process("Please change my sign off", snippets: snippets), "Please change my sign off")
check("Snippet protected", process("signature", snippets: [.init(spoken: "signature", written: "comma new line")]), "comma new line")
check("Opt-in commands", process("comma new line", commands: false), "comma new line")
check("Silence", process(" \n "), "")
check("Preserve meaning", process("Do not ship 1030 units to Jane."), "Do not ship 1030 units to Jane.")
check("Time words", Formatting.clean("Meet at ten thirty AM."), "Meet at 10:30 AM.")
check("Time digits", Formatting.clean("At 1030 AM"), "At 10:30 AM")
check("Invalid time", Formatting.clean("At 9960 AM"), "At 9960 AM")
check("Money", Formatting.clean("Budget three hundred dollars"), "Budget $300")
check("Ambiguous numbers", Formatting.clean("one two dollars"), "one two dollars")
check("Self correction", Formatting.clean("Meet Friday scratch that Thursday."), "Meet Thursday.")
check("Preserve meaningful filler", Formatting.clean("I like this, you know."), "I like this, you know.")
check("Conservative filler", Formatting.clean("um, do not send it"), "do not send it")
func decide(_ silence: TimeInterval, text: Bool = true, readyAgo: TimeInterval? = 10, held: Bool = false, pause: TimeInterval = 2) -> Endpointing.Decision {
    let now = Date()
    return Endpointing.decide(now: now, lastEvidence: now.addingTimeInterval(-silence), hasText: text, recognizerReadyAt: readyAgo.map { now.addingTimeInterval(-$0) }, held: held, pause: pause)
}
func checkDecision(_ name: String, _ actual: Endpointing.Decision, _ expected: Endpointing.Decision) { check(name, String(describing: actual), String(describing: expected)) }
checkDecision("Speaking keeps listening", decide(0.1), .listen(pauseProgress: 0))
checkDecision("Pause reaches stop", decide(2.0), .finish)
check("Pause just short keeps listening", String(format: "%.2f", decide(1.9).progress), "0.94")
checkDecision("Holding never auto-stops", decide(30, held: true), .listen(pauseProgress: 0))
checkDecision("Silence before speech waits", decide(5, text: false), .listen(pauseProgress: 0))
checkDecision("Nothing said dismisses", decide(9, text: false), .dismiss)
checkDecision("Model still loading never dismisses", decide(30, text: false, readyAgo: nil), .listen(pauseProgress: 0))
checkDecision("Recently ready doesn't dismiss", decide(30, text: false, readyAgo: 3), .listen(pauseProgress: 0))
check("Longer pause setting respected", String(format: "%.2f", decide(2.5, pause: 3).progress), "0.81")
check("Progress midway", String(format: "%.2f", decide(1.2).progress), "0.50")
var gate = NoiseGate()
for _ in 0..<40 { _ = gate.isSpeech(0.3) }   // steady fan noise
check("Steady noise is not speech", String(gate.isSpeech(0.32)), "false")
check("Voice over noise is speech", String(gate.isSpeech(0.75)), "true")
extension Endpointing.Decision {
    var progress: Double { if case .listen(let p) = self { return p }; return -1 }
}
check("Join sentences with a space", Joining.separator(after: "Hello there.", before: "How are you?", sameField: true), " ")
check("No space in a different field", Joining.separator(after: "Hello there.", before: "How are you?", sameField: false), "")
check("No space after a new line", Joining.separator(after: "Dear Sam,\n", before: "Thanks", sameField: true), "")
check("No space before punctuation", Joining.separator(after: "Hello", before: ", world", sameField: true), "")
check("No space for the first sentence", Joining.separator(after: nil, before: "Hello", sameField: true), "")
check("Stray punctuation is not a sentence", process(",…"), "")
check("Spoken punctuation still works", process("comma", commands: true), ",")
// Sentence seams, taken from real session history
check("Collapse ?,..", Segmenting.tidy("a little bit below?,.. Keep on doing"), "a little bit below? Keep on doing")
check("Collapse .,....", Segmenting.tidy("works really.,.... How's it going?"), "works really. How's it going?")
check("Collapse .,", Segmenting.tidy("do that., you, can you"), "do that. you, can you")
check("Collapse ??", Segmenting.tidy("on your end??"), "on your end?")
check("Drop hesitation ellipsis", Segmenting.tidy("I was thinking… maybe"), "I was thinking maybe")
check("Drop trailing dots", Segmenting.tidy("so..."), "so")
check("Keep normal punctuation", Segmenting.tidy("Mike, check. Is it 3.5 or U.S.?"), "Mike, check. Is it 3.5 or U.S.?")
check("Leading junk dropped after a finished sentence", Segmenting.piece(after: "How are you?", next: ",.. Fine thanks", sameField: true), " Fine thanks")
check("Late period returns to its sentence", Segmenting.piece(after: "How are you", next: ".. fine thanks", sameField: true), ". Fine thanks")
check("Only junk inserts nothing", Segmenting.piece(after: "Done.", next: ",…", sameField: true), "")
check("First sentence leading junk", Segmenting.piece(after: nil, next: ", Hello", sameField: true), "Hello")
check("Different field, no join", Segmenting.piece(after: "Hi", next: ". Next", sameField: false), "Next")
// Usage analytics
var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
let today = calendar.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 12))!
func daysAgo(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today)! }
var usage: [DayUsage] = []
Usage.add(words: 150, speakingSeconds: 60, newDictation: true, on: today, to: &usage, calendar: calendar)
Usage.add(words: 50, speakingSeconds: 20, newDictation: false, on: today, to: &usage, calendar: calendar)
Usage.add(words: 100, speakingSeconds: nil, newDictation: true, on: daysAgo(1), to: &usage, calendar: calendar)
Usage.add(words: 80, speakingSeconds: 30, newDictation: true, on: daysAgo(10), to: &usage, calendar: calendar)
check("Word count ignores punctuation", String(Usage.wordCount("Hello, world — it's 3 pm ...")), "5")
check("Sentences of one session share a day", String(usage.count), "3")
let week = Usage.summary(usage, lastDays: 7, today: today, calendar: calendar)
check("Week totals", "\(week.words) words, \(week.dictations) dictations", "300 words, 2 dictations")
// 300 words typed at 40 wpm = 450 s; spoken: 80 s measured + 100 untimed words at 150 wpm (40 s) = 120 s
check("Time saved", String(Int(week.secondsSaved)), "330")
check("Pace uses timed speech only", String(format: "%.0f", week.speakingPace ?? 0), "150")
check("All-time includes older days", String(Usage.summary(usage, lastDays: nil, today: today, calendar: calendar).words), "380")
check("Daily series is oldest first with gaps", Usage.dailyWords(usage, count: 3, today: today, calendar: calendar).map { String($0.words) }.joined(separator: ","), "0,100,200")
check("Streak counts back from today", String(Usage.streak(usage, today: today, calendar: calendar)), "2")
check("Streak survives an unused morning", String(Usage.streak(usage, today: calendar.date(byAdding: .day, value: 1, to: today)!, calendar: calendar)), "2")
check("Days tracked", String(Usage.daysTracked(usage, today: today, calendar: calendar)), "11")
check("Pace waits for enough speech", String(Usage.Summary(words: 5, dictations: 1, speakingSeconds: 3, timedWords: 5).speakingPace == nil), "true")
// Two languages side by side (confidences from a real replay: English vs Hindi recognizers on English speech)
check("Best language wins the sentence", String(Languages.bestIndex([0.97, 0.93]) ?? -1), "0")
check("A silent recognizer can't win", String(Languages.bestIndex([nil, 0.62]) ?? -1), "1")
check("Live view holds within the margin", String(Languages.leader(confidences: [0.90, 0.93], current: 0)), "0")
check("Live view switches when clearly better", String(Languages.leader(confidences: [0.62, 0.90], current: 0)), "1")
check("Confidence is weighted by length", String(format: "%.2f", Languages.mean([(1.0, 30), (0.0, 10)]) ?? -1), "0.75")
// AI cleanup guard
check("Accept filler removal", String(CleanupCheck.accept(original: "um so I think we should uh ship it", cleaned: "So I think we should ship it.")), "true")
check("Accept self-correction", String(CleanupCheck.accept(original: "let's meet on Friday no wait Thursday at ten", cleaned: "Let's meet on Thursday at 10.")), "true")
check("Reject an answer", String(CleanupCheck.accept(original: "what is the capital of France", cleaned: "The capital of France is Paris.")), "false")
check("Reject a rewrite", String(CleanupCheck.accept(original: "send the deck to Sam tonight", cleaned: "Please forward the presentation to Sam this evening.")), "false")
check("Reject gutting the sentence", String(CleanupCheck.accept(original: "can you review the pricing page and the onboarding flow today", cleaned: "Review it.")), "false")
check("Unwrap quotes and labels", CleanupCheck.unwrap("Cleaned text: \"Ship it today.\""), "Ship it today.")
check("Digit amounts", Formatting.clean("The budget is around 300 dollars for the offsite."), "The budget is around $300 for the offsite.")
check("Decimal amounts", Formatting.clean("It costs 4.50 dollars"), "It costs $4.50")
check("Ordinal words", Formatting.clean("The call is on the 5th floor, 2nd door."), "The call is on the fifth floor, second door.")
check("Ordinal starts a sentence", Formatting.clean("1st, open the file."), "First, open the file.")
check("Dates keep digits", Formatting.clean("Ship it on Oct 5th or the 3rd of May."), "Ship it on Oct 5th or the 3rd of May.")
check("Big ordinals keep digits", Formatting.clean("The 21st and 10th tries."), "The 21st and 10th tries.")
check("Wrong suffix untouched", Formatting.clean("The 3th one."), "The 3th one.")
check("Scratch that is a command", String(VoiceCommands.isUndo("Scratch that.")), "true")
check("Polite undo is a command", String(VoiceCommands.isUndo("delete that, please")), "true")
check("A sentence mentioning it is not", String(VoiceCommands.isUndo("Can you scratch that idea from the list?")), "false")
check("Reject dropping maybe", String(CleanupCheck.accept(original: "we could uh maybe ship the update on Friday", cleaned: "We could ship the update on Friday.")), "false")
check("Correction may drop the cue word no", String(CleanupCheck.accept(original: "the deadline is Monday no Tuesday", cleaned: "The deadline is Tuesday.")), "true")
check("AI only when correcting", "\(CleanupCheck.hasCorrection("so I was thinking we could ship it")) \(CleanupCheck.hasCorrection("Friday no wait Thursday")) \(CleanupCheck.hasCorrection("scratch that, make it Saturday"))", "false true true")
check("Elongated fillers", Formatting.clean("Ummm, I think uhh we should, hmm, ship it"), "I think we should ship it")
check("Filler before a period", Formatting.clean("Send it today, uh."), "Send it today.")
check("Stutters", Formatting.clean("I I think the the pricing page is fine"), "I think the pricing page is fine")
check("Legit repeats stay", Formatting.clean("I know that that is true"), "I know that that is true")
check("Filler ranges for display", String(Fillers.ranges(in: "Um, so uhh we ship").count), "2")
check("Capital after a leading filler", Formatting.clean("Um, so I was thinking we could, uh, maybe ship it."), "So I was thinking we could maybe ship it.")
// Near-miss names and terms (a tiny stand-in for the system spell checker)
let english: Set<String> = ["prices", "pricing", "primary", "kites", "the", "for", "set", "up", "we", "are", "it"]
func snap(_ text: String, _ terms: [String] = ["Kubernetes", "Priya", "Anthropic"]) -> String { Vocabulary.correct(text, terms: terms, isWord: { english.contains($0.lowercased()) }) }
check("Snaps a near miss", snap("we are setting it up for Kubernetis."), "we are setting it up for Kubernetes.")
check("Drops a stray apostrophe", snap("setting it up for Kuberneti's"), "setting it up for Kubernetes")
check("Keeps a real possessive", snap("That is Pria's laptop"), "That is Priya's laptop")
check("Leaves correct possessives alone", snap("Priya's laptop"), "Priya's laptop")
check("Never changes real words", snap("Check the prices and the primary plan", ["Priyas", "Primarly"]), "Check the prices and the primary plan")
check("Ignores distant words", snap("Ask Anthony about it"), "Ask Anthony about it")
// Cleanup receipt
func receipt(_ said: String, _ inserted: String) -> String {
    Receipt.marks(said: said, inserted: inserted).map { $0.removed ? "~\($0.text)~" : $0.text }.joined(separator: " ")
}
check("Receipt shows a correction", receipt("Meet on Thursday. No, Friday. Scratch that, make it Saturday.", "Meet on Saturday."),
      "Meet on ~Thursday.~ ~No,~ ~Friday.~ ~Scratch~ ~that,~ ~make~ ~it~ Saturday.")
check("Receipt shows fillers", receipt("Um, I think, uh, we ship.", "I think we ship."), "~Um,~ I think ~uh,~ we ship.")
check("Nothing removed, nothing to show", String(Receipt.hasRemovals(Receipt.marks(said: "Ship it.", inserted: "Ship it."))), "false")
check("Misheard scratch that", "\(VoiceCommands.isUndo("Sketch that.")) \(CleanupCheck.hasCorrection("how we can, no, sketch that"))", "true true")
check("Replacements are marked", Receipt.marks(said: "budget three hundred dollars", inserted: "budget $300").map { $0.added ? "+\($0.text)" : $0.removed ? "-\($0.text)" : $0.text }.joined(separator: " "), "budget -three -hundred -dollars +$300")
check("Fix count groups runs", String(Receipt.fixCount(Receipt.marks(said: "Um, meet on Thursday. No, Friday. Ship the the deck.", inserted: "Meet on Friday. Ship the deck."))), "3")
check("Formatting alone is no fix", String(Receipt.fixCount(Receipt.marks(said: "ship it", inserted: "Ship it."))), "0")
var fixesDays: [DayUsage] = []
Usage.add(words: 10, speakingSeconds: nil, newDictation: true, fixes: 2, on: today, to: &fixesDays, calendar: calendar)
Usage.add(words: 5, speakingSeconds: nil, newDictation: false, fixes: 1, on: today, to: &fixesDays, calendar: calendar)
check("Fixes add up", String(Usage.summary(fixesDays, lastDays: 7, today: today, calendar: calendar).fixes), "3")
let legacy = try! JSONDecoder().decode(DayUsage.self, from: Data(#"{"day":"2026-09-30","words":5,"dictations":1,"speakingSeconds":0,"timedWords":0}"#.utf8))
check("Days saved before fixes still load", String(legacy.fixes == nil), "true")
// From today's recordings
check("Reject a correction that only drops the cue", String(CleanupCheck.accept(original: "set up a meeting for this coming Thursday? No, Friday, make it Friday.", cleaned: "Set up a meeting for this coming Thursday? Friday, make it Friday.")), "false")
check("Reject dropping scratch that alone", String(CleanupCheck.accept(original: "a meeting for this Friday? No scratch that. Make it Saturday.", cleaned: "A meeting for this Friday? Make it Saturday.")), "false")
check("Accept a real resolution", String(CleanupCheck.accept(original: "a meeting for this Friday no scratch that make it Saturday", cleaned: "A meeting for this Saturday.")), "true")
check("Accept filler-only cleanup with a cue present", String(CleanupCheck.accept(original: "Wait, let's commit and um, end with a, um, sample prompt for Lyra.", cleaned: "Wait, let's commit and end with a sample prompt for Lyra.")), "true")
check("Capital after a mid-text filler", Formatting.clean("Should save us a lot. Um, not a lot, but good enough."), "Should save us a lot. Not a lot, but good enough.")
check("Trailing scratch that drops its sentence", VoiceCommands.applyScratch("Let's ship the update on Monday, scratch that. Let's ship the update on Wednesday."), "Let's ship the update on Wednesday.")
check("Scratch that alone drops the sentence before", VoiceCommands.applyScratch("Ship it Monday. Scratch that. Ship it Friday."), "Ship it Friday.")
check("Scratch that mid-word stays", VoiceCommands.applyScratch("I scratched that idea off the list."), "I scratched that idea off the list.")
check("Untouched without the cue", VoiceCommands.applyScratch("Did you see it? Let me know."), "Did you see it? Let me know.")
check("Abbreviations stay whole without the cue", VoiceCommands.applyScratch("Let's meet at 3:30 p.m. on Thursday, about Node.js 3.5 e.g. pricing."), "Let's meet at 3:30 p.m. on Thursday, about Node.js 3.5 e.g. pricing.")
check("Abbreviations stay whole with the cue", VoiceCommands.applyScratch("Meet at 3:30 p.m., scratch that. Meet at 4 p.m. on Friday."), "Meet at 4 p.m. on Friday.")
check("p.m. survives cleanup", TextProcessor.process(VoiceCommands.applyScratch(Segmenting.tidy("Call me at 3:30 p.m.")), commands: true, cleanup: true, dictionary: [], snippets: []), "Call me at 3:30 p.m.")
check("Abbreviation keeps the mark after it", Segmenting.tidy(" Beta goes out Friday at 3:30 p.m., and e.g., ads. Is it 3 p.m.?"), "Beta goes out Friday at 3:30 p.m., and e.g., ads. Is it 3 p.m.?")
check("Stray marks after a word still collapse", Segmenting.tidy("Okay.,"), "Okay.")
// A new session's first sentence in a field that already has text
check("Space after a sentence already in the field", Joining.lead(before: ".", next: "Mike, check the deck."), " ")
check("No space at the start of a field", Joining.lead(before: nil, next: "Mike"), "")
check("No space after a space or line break", Joining.lead(before: " ", next: "Mike") + Joining.lead(before: "\n", next: "Mike"), "")
check("Space after a word or number", Joining.lead(before: "e", next: "How's it going") + "|" + Joining.lead(before: "0", next: "Cool"), " | ")
check("No space after an opening bracket or quote", Joining.lead(before: "(", next: "Mike") + Joining.lead(before: "“", next: "Mike"), "")
check("No space before punctuation", Joining.lead(before: ".", next: ", then"), "")
// Built-in tech vocabulary
let everyday: Set<String> = ["get", "setting", "it", "up", "for"]
func tech(_ text: String) -> String { TechVocabulary.apply(text) }
check("Names get their spelling", tech("push it to github and share the figma file"), "push it to GitHub and share the Figma file")
check("Split names join", tech("we moved to next js and vs code"), "we moved to Next.js and VS Code")
check("get status is git status", tech("Open the terminal, run, get status, then push."), "Open the terminal, run, git status, then push.")
check("get stays get elsewhere", tech("I'll get the status report"), "I'll get the status report")
check("Everyday words stay lowercase", tech("let's react quickly, cut some slack, rest a bit and keep it linear"), "let's react quickly, cut some slack, rest a bit and keep it linear")
check("Brand names the spell checker accepts still get fixed", tech("deploy javascript on kubernetes via the api in xcode"), "deploy JavaScript on Kubernetes via the API in Xcode")
check("Windows the OS vs windows", tech("open the windows"), "open the windows")
check("Clear context capitalizes them", tech("post it in slack and file a linear ticket"), "post it in Slack and file a Linear ticket")
check("Acronyms", tech("the api and sdk need oauth and ci/cd"), "the API and SDK need OAuth and CI/CD")
check("cd stays a command", tech("cd into the folder"), "cd into the folder")
check("Already correct is untouched", tech("Next.js on Vercel with PostgreSQL"), "Next.js on Vercel with PostgreSQL")
check("Built-in terms fix near misses", Vocabulary.correct("setting it up for Kubernetis", terms: TechVocabulary.terms, isWord: { everyday.contains($0.lowercased()) }), "setting it up for Kubernetes")
// Held-out script 11, as heard
let realWords: Set<String> = ["versal", "superbase", "print", "removing", "the", "backend", "from", "to", "and", "switching", "database", "next", "mark", "monday", "friday"]
func names(_ text: String) -> String { Vocabulary.correct(TechVocabulary.apply(text), terms: TechVocabulary.terms, isWord: { realWords.contains($0.lowercased()) }) }
check("Names heard as names snap", names("Removing the backend from Hiroku to Versal and switching the database to Superbase, next print."),
      "Removing the backend from Heroku to Vercel and switching the database to Supabase, next print.")
check("Capitalized ordinary names stay", names("Ask Mark about Monday and Friday"), "Ask Mark about Monday and Friday")
check("Known mishearings apply anywhere", names("Versal is fast."), "Vercel is fast.")
check("A sentence-initial real word isn't treated as a name", Vocabulary.correct("Print it now.", terms: TechVocabulary.terms, isWord: { realWords.contains($0.lowercased()) }), "Print it now.")
// Meeting notes
let meetingLines: [MeetingNotes.Line] = [.init(speaker: .them, start: 5, text: "Can we ship Friday?"), .init(speaker: .me, start: 0, text: "Hi all."),
                                         .init(speaker: .me, start: 2, text: "Quick sync on the launch."), .init(speaker: .them, start: 7, text: " ")]
check("Meeting lines merge by speaker in time order", MeetingNotes.transcript(MeetingNotes.merge(meetingLines)).joined(separator: "|"), "You: Hi all. Quick sync on the launch.|Others: Can we ship Friday?")
check("One speaker is not labeled", MeetingNotes.transcript(MeetingNotes.merge([.init(speaker: .me, start: 0, text: "Note to self.")])).joined(), "Note to self.")
let longSpeech = (1...30).map { "Sentence number \($0) is here." }.joined(separator: " ")
check("Long speech splits into paragraphs between sentences", MeetingNotes.merge([.init(speaker: .me, start: 0, text: longSpeech)]).map { String(MeetingNotes.words($0.text)) }.joined(separator: ","), "90,60")
check("Chunks split between paragraphs", MeetingNotes.chunks(["one two three", "four five", "six"], words: 4).joined(separator: "|"), "one two three|four five\nsix")
let reply = """
**Title:** Launch sync
## Summary
- The launch moves to Friday.
Nonetheless, QA needs two more days.
Decisions:
1. Ship Friday
ACTION ITEMS
• Priya books the room
- [ ] Rohit updates the pricing page
"""
let parsed = MeetingNotes.parse(reply)
check("Notes title", parsed.title, "Launch sync")
check("Notes summary", parsed.summary.joined(separator: "|"), "The launch moves to Friday.|Nonetheless, QA needs two more days.")
check("Notes decisions", parsed.decisions.joined(separator: "|"), "Ship Friday")
check("Notes actions", parsed.actions.joined(separator: "|"), "Priya books the room|Rohit updates the pricing page")
check("Empty sections stay empty", MeetingNotes.parse("Summary:\n- Short call.\nAction items:\n- None.\nDecisions:\nNo decisions were made.").actions.count + MeetingNotes.parse("Decisions:\nNo decisions were made.").decisions.count == 0 ? "empty" : "kept", "empty")
check("Notes title is the gist", MeetingNotes.title(topic: " Launch sync.", date: Date(timeIntervalSince1970: 1_791_906_060), timeZone: TimeZone(identifier: "UTC")!), "Launch sync")
check("Notes title without a topic", MeetingNotes.title(topic: "", date: Date(timeIntervalSince1970: 1_791_906_060), timeZone: TimeZone(identifier: "UTC")!), "Meeting on Oct 13")
check("Old title prefix dropped", MeetingNotes.title(topic: "Wisp-2026-10-20 17:51- Pricing review", date: Date(), timeZone: TimeZone(identifier: "UTC")!), "Pricing review")
check("Note source: call", NoteLibrary.source(call: "Google Meet", imported: false), "Google Meet")
check("Note source: no call", NoteLibrary.source(call: nil, imported: false), "Desktop")
check("Note source: import", NoteLibrary.source(call: "Zoom", imported: true), "Imported recording")
let savedNotes = [SavedNote(id: "a", title: "Pricing review", startedAt: Date(timeIntervalSince1970: 100), duration: 60, source: "Zoom", document: "Summary\n- Raise the Pro plan to $12\n\nTranscript\nYou: hi", audio: [], savedAt: Date()),
                  SavedNote(id: "b", title: "Launch sync", startedAt: Date(timeIntervalSince1970: 200), duration: 60, source: "Google Meet", document: "Summary\n- Launch moves to Friday", audio: [], savedAt: Date())]
check("Notes newest first", NoteLibrary.sorted(savedNotes).map(\.id).joined(), "ba")
check("Notes search all words", NoteLibrary.search(savedNotes, "pro PLAN").map(\.id).joined(), "a")
check("Notes search by source", NoteLibrary.search(savedNotes, "meet").map(\.id).joined(), "b")
check("Note preview", NoteLibrary.preview(savedNotes[0].document), "Raise the Pro plan to $12")
check("Note blocks", String(describing: NoteLibrary.blocks("Summary\n- Point\nYou: hi\nPlain")), String(describing: [NoteLibrary.Block.heading("Summary"), .bullet("Point"), .turn(speaker: "You", text: "hi"), .paragraph("Plain")]))
let meetingDocument = MeetingNotes.document(notes: .init(summary: ["Launch moves"], actions: ["You: tell marketing"]), transcript: ["You: hi", "Others: hello"])
check("Notes document", meetingDocument, "Summary\n- Launch moves\n\nAction items\n- You: tell marketing\n\nTranscript\nYou: hi\n\nOthers: hello")
check("Edited document becomes Notes HTML", MeetingNotes.html(title: "A <b>", subtitle: "Today", document: meetingDocument + "\n\n## Extra\nx < y"),
      "<div><h1>A &lt;b&gt;</h1></div><div>Today</div><div><br></div><div><h2>Summary</h2></div><ul><li>Launch moves</li></ul><div><br></div><div><h2>Action items</h2></div><ul><li>You: tell marketing</li></ul><div><br></div><div><h2>Transcript</h2></div><div><b>You</b>: hi</div><div><br></div><div><b>Others</b>: hello</div><div><br></div><div><br></div><div><h2>Extra</h2></div><div>x &lt; y</div>")
check("Speech service errors read plainly", FriendlyError.message("RecogRejected"), "Apple’s speech service was busy. Try again in a moment.")
check("Raw NSError text is hidden", FriendlyError.message("The operation couldn’t be completed. (com.apple.coreaudio.avfaudio error -10868.)"), "The audio device couldn’t start. Check your sound settings and try again.")
check("Wisp's own messages pass through", FriendlyError.message("Microphone access is off."), "Microphone access is off.")
// Importing a recording
check("Voice memos and video files are accepted", ["Team sync.M4A", "call.mp4", "memo.mp3", "a.wav", "notes.txt", "noext"].map { MeetingImport.accepts($0) ? "y" : "n" }.joined(), "yyyynn")
check("Small recordings attach as they are", String(describing: MeetingImport.attachment(size: 12_000_000)), "original")
check("Large recordings attach as a compact copy", String(describing: MeetingImport.attachment(size: 50_000_001)), "compactCopy")
check("Reading is the first tenth of progress", String(MeetingImport.percent(read: 600, transcribed: 0, duration: 600)), "10")
check("Transcribing fills the rest", String(MeetingImport.percent(read: 600, transcribed: 300, duration: 600)), "55")
check("Progress never claims done early", String(MeetingImport.percent(read: 700, transcribed: 700, duration: 600)), "99")
check("Progress without a duration", String(MeetingImport.percent(read: 5, transcribed: 5, duration: 0)), "0")
check("Imported topic is the file name", MeetingImport.topic(fileName: "Team sync 3.m4a"), "Team sync 3")
check("Imported topic without a name", MeetingImport.topic(fileName: ".m4a"), "Recording")
check("Imported notice names the file", MeetingImport.notice(fileName: "a.m4a"), "Made from “a.m4a”. One recording can’t tell voices apart, so the transcript isn’t split by speaker.")
check("Imported speech is one unlabeled voice", MeetingNotes.transcript(MeetingNotes.merge([.init(speaker: .me, start: 0, text: "Hi."), .init(speaker: .me, start: 3, text: "Hello.")])).joined(separator: "|"), "Hi. Hello.")
// Accurate model (Parakeet) vs Apple, per sentence
check("Accurate words win", EngineChoice.pick(apple: " We fixed the onboarding bog.", accurate: "We fixed the onboarding bug.", confidence: 0.95).text, " We fixed the onboarding bug.")
check("Unsure reading that disagrees keeps Apple's words", EngineChoice.pick(apple: "Yeah, she's so cool, no?", accurate: "Yeah the copy ignore at least so cool no other separate", confidence: 0.76).text, "Yeah, she's so cool, no?")
check("Unsure reading much longer keeps Apple's words", EngineChoice.pick(apple: "Ship it today.", accurate: "Ship it today and then we will see what the team says.", confidence: 0.8).text, "Ship it today.")
check("Sure reading wins even when it disagrees", EngineChoice.pick(apple: "Mike check.", accurate: "Mic check.", confidence: 0.9).text, "Mic check.")
check("Unsure reading that agrees still wins", EngineChoice.pick(apple: "Look back window plus unique key.", accurate: "Look back window plus unique key.", confidence: 0.8).source.rawValue, "accurate")
check("No answer keeps Apple's words", EngineChoice.pick(apple: "Hello there.", accurate: nil, confidence: 0).text, "Hello there.")
check("Unsure short reading is noise", EngineChoice.pick(apple: "", accurate: "Yeah.", confidence: 0.63).text, "")
check("A much shorter reading never replaces Apple's", EngineChoice.pick(apple: "Hi Alex, the beta goes out next Tuesday and the page is ready.", accurate: "Hi Alex.", confidence: 0.97).text, "Hi Alex, the beta goes out next Tuesday and the page is ready.")
check("Parakeet's fillers are dropped", EngineChoice.withoutFillers("Uh, so I think um the flow needs uh work."), "So I think the flow needs work.")
check("Hyphenated sounds aren't fillers", EngineChoice.withoutFillers("Mm-hmm. Hold on, uh-huh."), "Mm-hmm. Hold on, uh-huh.")
check("Capital after a dropped filler", EngineChoice.withoutFillers("Yeah, sounds good. Uh grab coffee on the way."), "Yeah, sounds good. Grab coffee on the way.")
check("Parakeet languages", ["en-US", "en-IN", "de_DE", "hi-IN", "mul-IN", "ja-JP"].map { EngineChoice.supports(locale: $0) ? "y" : "n" }.joined(), "yyynnn")
let heardWords: [EngineChoice.Word] = [("Uh", 0.0, 0.2, 0.9), ("Hi", 0.3, 0.5, 0.95), ("team.", 0.5, 0.8, 0.95), ("Ship", 1.0, 1.2, 0.9),
    ("it", 1.2, 1.3, 0.9), ("Friday", 1.3, 1.6, 0.9), ("Then", 4.0, 4.2, 0.9), ("we", 4.2, 4.3, 0.9), ("talk.", 4.3, 4.6, 0.9), ("Yeah.", 9.0, 9.2, 0.5)]
    .map { EngineChoice.Word(text: $0.0, start: $0.1, end: $0.2, confidence: $0.3) }
check("Parakeet's words become lines by sentence and pause", EngineChoice.lines(heardWords, speaker: .them).map { "\($0.start)|\($0.text)" }.joined(separator: " / "),
      "0.0|Hi team. / 1.0|Ship it Friday / 4.0|Then we talk.")
let appleSide = [MeetingNotes.Line(speaker: .me, start: 0, text: "We fixed the onboarding bog and the next build is green today.")]
check("A meeting side takes Parakeet's lines", EngineChoice.side(apple: appleSide, accurate: [.init(speaker: .me, start: 0, text: "We fixed the onboarding bug and the next build is green today.")]).source.rawValue, "accurate")
check("A much shorter side keeps Apple's lines", EngineChoice.side(apple: appleSide, accurate: [.init(speaker: .me, start: 0, text: "We fixed it.")]).source.rawValue, "apple")
check("No reading keeps Apple's lines", EngineChoice.side(apple: appleSide, accurate: []).source.rawValue, "apple")
let echoCall: [MeetingNotes.Line] = [.init(speaker: .me, start: 8.2, text: "Elon Musk has called 2008 the worst year of his life."),
    .init(speaker: .them, start: 44.4, text: "My 1st guess is the man who made electric cars a thing, and is working on reusable rockets."),
    .init(speaker: .me, start: 44.5, text: "My first guess is the man who made electric cars a thing and is working on reusable rocket."),
    .init(speaker: .me, start: 50, text: "Yes, exactly."), .init(speaker: .me, start: 52, text: "I think it's Elon Musk, honestly.")]
check("The microphone's echo of the other side is dropped", MeetingNotes.withoutEcho(echoCall).map { "\($0.speaker.rawValue) \(Int($0.start))" }.joined(separator: ", "), "You 8, Others 44, You 50, You 52")
let shortEcho: [MeetingNotes.Line] = [.init(speaker: .them, start: 24.0, text: "No."), .init(speaker: .me, start: 24.2, text: "No."),
    .init(speaker: .them, start: 30.0, text: "Do you work weekends?"), .init(speaker: .me, start: 33.0, text: "No.")]
check("A short echo is dropped, a short reply is kept", MeetingNotes.withoutEcho(shortEcho).map { "\($0.speaker.rawValue) \(Int($0.start))" }.joined(separator: ", "), "Others 24, Others 30, You 33")
check("Live words that repeat the other side are an echo", String(MeetingNotes.echoes("well I'm so thrilled you're", of: ["Well, I'm so thrilled you're here", ""])), "true")
check("Live words of your own are not", String(MeetingNotes.echoes("I think we should ship it", of: ["Well, I'm so thrilled you're here"])), "false")
check("Without the other side, nothing is an echo", String(MeetingNotes.withoutEcho(echoCall.filter { $0.speaker == .me }).count), "4")
let videoWords = [("You", 40.3, 40.5), ("really", 40.5, 40.7), ("do.", 40.8, 41.0), ("Yeah,", 41.9, 42.0), ("you", 42.1, 42.2), ("like", 42.3, 42.5), ("laughing.", 42.5, 42.9),
                  ("Do", 50.0, 50.2), ("you", 50.2, 50.3), ("agree?", 50.3, 50.7)]
    .map { EngineChoice.Word(text: $0.0, start: $0.1, end: $0.2, confidence: 0.9) }
let micWords = [("You", 41.0, 41.2), ("like", 41.3, 41.5), ("I", 41.6, 41.7), ("do.", 41.8, 42.0), ("I", 52.0, 52.1), ("do.", 52.2, 52.4)]
    .map { EngineChoice.Word(text: $0.0, start: $0.1, end: $0.2, confidence: 0.9) }
check("Words heard at the same moment as the other side's are echo; a later reply is kept",
      EngineChoice.lines(micWords, speaker: .me, echoOf: videoWords).map(\.text).joined(separator: " | "), "I do.")
// Offering notes when a call starts
check("Call apps by their microphone process", ["us.zoom.xos", "com.microsoft.teams2", "com.apple.avconferenced", "com.google.Chrome.helper", "com.apple.WebKit.GPU", "studio.wisp.mac", "com.apple.CoreSpeech", ""]
    .map { CallApps.name(forBundleID: $0) ?? "-" }.joined(separator: ","), "Zoom,Teams,FaceTime,Chrome,Safari,-,-,-")
check("The offer's question", CallApps.question(app: "Zoom") + " / " + CallApps.question(app: "Chrome"), "Zoom call? / A call in Chrome?")
check("Helpers map to their app", ["com.google.Chrome.helper", "com.apple.WebKit.GPU", "com.apple.avconferenced", "org.whispersystems.signal-desktop"]
    .map { CallApps.app(forBundleID: $0)?.id ?? "-" }.joined(separator: ","), "com.google.Chrome,com.apple.Safari,com.apple.FaceTime,org.whispersystems.signal-desktop")
check("Meeting services in browser titles", ["Meet - Daily Scrum - Google Chrome", "Weekly sync | Microsoft Teams", "Huddle with Priya – Slack", "Zoom Meeting", "Inbox - Gmail", "ChatGPT"]
    .map { CallApps.service(inTitle: $0) ?? "-" }.joined(separator: ","), "Google Meet,Teams,Slack,Zoom,-,-")
let chrome = CallApps.app(forBundleID: "com.google.Chrome.helper")!
check("A browser is a call only on a meeting page; without titles it's offered as before; a call app always is",
      [CallApps.call(app: chrome, titles: ["Inbox - Gmail", "Meet - Standup - Google Chrome"]), CallApps.call(app: chrome, titles: ["ChatGPT"]),
       CallApps.call(app: chrome, titles: []), CallApps.call(app: CallApps.app(forBundleID: "us.zoom.xos")!, titles: ["anything"])]
          .map { $0 ?? "-" }.joined(separator: ","), "Google Meet,-,Chrome,Zoom")
check("The offer names the meeting service", CallApps.question(app: "Google Meet"), "Google Meet call?")
// Telling voices apart on one side
let callLines = [MeetingNotes.Line(speaker: .them, start: 0, text: "Thanks for joining, let's start with the launch."),
                 MeetingNotes.Line(speaker: .me, start: 4, text: "Sounds good."),
                 MeetingNotes.Line(speaker: .them, start: 6, text: "The build is ready for QA tomorrow morning."),
                 MeetingNotes.Line(speaker: .them, start: 10, text: "Hmm."),
                 MeetingNotes.Line(speaker: .them, start: 11, text: "And marketing needs the copy by Friday.")]
let callTurns = [Voices.Turn(voice: "S7", start: 0, end: 3.5), Voices.Turn(voice: "S2", start: 6, end: 9.5),
                 Voices.Turn(voice: "S9", start: 10, end: 10.6), Voices.Turn(voice: "S7", start: 11, end: 14)]
let voiced = Voices.label(callLines, side: .them, turns: callTurns)
check("Voices are numbered by who speaks first; a one-word voice joins the one before; You is untouched",
      voiced.map(\.name).joined(separator: ","), "Speaker 1,You,Speaker 2,Speaker 2,Speaker 1")
check("One voice keeps the side's name", Voices.label(callLines, side: .them, turns: [Voices.Turn(voice: "A", start: 0, end: 20)]).map(\.name).joined(separator: ","),
      "Others,You,Others,Others,Others")
check("No turns, no change", Voices.label(callLines, side: .them, turns: []) == callLines ? "same" : "changed", "same")
check("A line between turns goes to the nearest", Voices.label([MeetingNotes.Line(speaker: .me, start: 5, text: "one two three four five"), MeetingNotes.Line(speaker: .me, start: 30, text: "six seven eight nine ten")],
      side: .me, turns: [Voices.Turn(voice: "A", start: 0, end: 4), Voices.Turn(voice: "B", start: 31, end: 33)]).map(\.name).joined(separator: ","), "Speaker 1,Speaker 2")
check("Different voices aren't merged into one paragraph", String(MeetingNotes.merge(voiced).count), "4")
check("Transcript names the voices", MeetingNotes.transcript(MeetingNotes.merge(voiced))[0], "Speaker 1: Thanks for joining, let's start with the launch.")
check("Speaker names are bold in Notes", MeetingNotes.html(title: "T", subtitle: "s", document: "Speaker 2: Hello there").contains("<b>Speaker 2</b>") ? "bold" : "plain", "bold")
check("A sentence with a colon isn't a speaker", MeetingNotes.isSpeakerName("Note") || MeetingNotes.isSpeakerName("Speaker one") ? "speaker" : "text", "text")
check("An import with voices says so", MeetingImport.notice(fileName: "a.m4a", voices: true).contains("Speaker 1") ? "yes" : "no", "yes")
let nine = Date(timeIntervalSince1970: 1_800_000_000)
let events = [MeetingEvent.Event(title: "Focus time", start: nine - 3600, end: nine + 3600),
              MeetingEvent.Event(title: "Launch sync", start: nine + 300, end: nine + 2100, attendees: ["Priya", "Alex"]),
              MeetingEvent.Event(title: "Holiday", start: nine - 86_400, end: nine + 86_400, allDay: true),
              MeetingEvent.Event(title: "Later", start: nine + 3600, end: nine + 5400, attendees: ["Sam"])]
check("The meeting is the event with people, under way or starting soon", MeetingEvent.pick(events, at: nine)?.title ?? "-", "Launch sync")
check("No event now", MeetingEvent.pick(events, at: nine + 20_000)?.title ?? "-", "-")
check("Calendar context for the notes", MeetingEvent.context(events[1]), "Calendar event: Launch sync. Invited: Priya, Alex.")
check("Spaced time", Formatting.clean("Invites go out Friday at 3 30 pm, and 3.30pm too."), "Invites go out Friday at 3:30 PM, and 3:30 PM too.")
check("Dotted time", Formatting.clean("The call starts at 10.30 AM."), "The call starts at 10:30 AM.")
check("Colon time unchanged", Formatting.clean("Call me at 3:30 p.m."), "Call me at 3:30 p.m.")
check("Dotted meridiem kept", Formatting.clean("Starts at 1030 a.m. sharp, ends 1130 AM."), "Starts at 10:30 a.m. sharp, ends 11:30 AM.")
check("Recognizers' spellings of tools", tech("Moving to Versale, then Warcell and Worcel. Build a voice in 11 labs or Eleven Labs, render in seed dance."), "Moving to Vercel, then Vercel and Vercel. Build a voice in ElevenLabs or ElevenLabs, render in Seedance.")
check("Hundreds as people say them", Formatting.clean("The budget went up to twelve hundred dollars."), "The budget went up to $1,200.")
// Per-app styles and learning from corrections
check("Casual drops the closing period", AppStyles.shape("Sounds good.", style: .casual).text, "Sounds good")
check("Casual keeps p.m. period", AppStyles.shape("See you at 3 p.m.", style: .casual).text, "See you at 3 p.m.")
check("Code lower-cases a Title-case first word", AppStyles.shape("Git status.", style: .code).text, "git status")
check("Code keeps API at the start", AppStyles.shape("API keys rotate.", style: .code).text, "API keys rotate")
check("Standard keeps the period", AppStyles.shape("Hello.", style: .standard).text, "Hello.")
check("Learns a retyped name", Corrections.learned(inserted: "Deploy to the cubernetes cluster.", field: "Notes\nDeploy to the Kubernetes cluster. More text", isWord: { ["the","cluster","deploy","to","we","on","friday","ship","tests","test","hello","talk","soon"].contains($0.lowercased()) })?.written ?? "-", "Kubernetes")
check("Learns a retyped case change", Corrections.learned(inserted: "Push it to github today.", field: "Push it to GitHub today.", isWord: { ["the","push","it","to","today"].contains($0.lowercased()) })?.written ?? "-", "GitHub")
check("Ignores a retyped ordinary word", Corrections.learned(inserted: "Ship the test today.", field: "Ship the tests today.", isWord: { ["ship","the","tests","test","today"].contains($0.lowercased()) })?.written ?? "-", "-")
// Names on screen in code editors
check("Spoken words join an on-screen file name", ScreenTerms.apply("open notes widget dot swift", terms: ["NotesWidget.swift"]), "open NotesWidget.swift")
check("Spoken words join an on-screen name without extension", ScreenTerms.apply("open notes widget", terms: ["NotesWidget.swift"]), "open NotesWidget")
check("Sentence period survives a screen name", ScreenTerms.apply("rename cursor formatting.", terms: ["cursorFormatting"]), "rename cursorFormatting.")
check("Spoken camelCase identifier joins", ScreenTerms.apply("call use state here", terms: ["useState"]), "call useState here")
check("Single word never becomes a file name", ScreenTerms.apply("the model is fine", terms: ["Model.swift"]), "the model is fine")
check("Spoken file extension joins a one-word file name", ScreenTerms.apply("edit model dot swift", terms: ["Model.swift"]), "edit Model.swift")
check("Sentence-start name is capitalised from the screen", ScreenTerms.apply("Notes widget is broken", terms: ["NotesWidget.swift"]), "NotesWidget is broken")
check("File name parts drop the extension", ScreenTerms.parts(of: "NotesWidget.swift").joined(separator: " "), "notes widget")
// Command mode
check("Command preamble dropped", CommandMode.accept(reply: "Here's the rewrite:\nHi team, quick update.", selection: "hey team update") ?? "-", "Hi team, quick update.")
check("Command quotes stripped", CommandMode.accept(reply: "\"Thanks so much!\"", selection: "thanks") ?? "-", "Thanks so much!")
check("Command fence stripped", CommandMode.accept(reply: "```\n- one\n- two\n```", selection: "one, two") ?? "-", "- one\n- two")
check("Command empty rejected", CommandMode.accept(reply: "", selection: "x") ?? "-", "-")
check("Command overlong rejected", CommandMode.accept(reply: String(repeating: "a", count: 5000), selection: "short") ?? "-", "-")
check("Command unchanged rejected", CommandMode.accept(reply: "same", selection: "same") ?? "-", "-")
// Note styles and catch-up
check("Catch-up bullets", CatchUp.parse("- a\n• b").joined(separator: "|"), "a|b")
check("Catch-up numbering", CatchUp.parse("1. Pricing\n2) Budget").joined(separator: "|"), "Pricing|Budget")
check("Catch-up none", CatchUp.parse("None.").joined(separator: "|"), "")
check("Catch-up plain fallback", CatchUp.parse("Pricing is set.").joined(separator: "|"), "Pricing is set.")
check("Catch-up recent", CatchUp.recent(["one two", "three four five"], words: 3).joined(separator: "|"), "three four five")
check("Template name", NoteTemplate.lecture.name, "Lecture or talk")
// Fn gestures: hold Fn to talk, Fn + O for continuous dictation
func fnRun(_ events: [FnGesture.Event]) -> String {
    var g = FnGesture()
    return events.map { event -> String in
        let r = g.handle(event)
        return "\(r.action)\(r.consume ? "+eat" : "")\(r.scheduleHold.map { "+hold\($0)" } ?? "")"
    }.joined(separator: " ")
}
let fnDown = FnGesture.Event.fn(down: true, otherModifiers: false), fnUp = FnGesture.Event.fn(down: false, otherModifiers: false)
let oDown = FnGesture.Event.keyDown(code: 31, fnDown: true, otherModifiers: false, autorepeat: false), oUp = FnGesture.Event.keyUp(code: 31)
check("Fn hold talks, release inserts", fnRun([fnDown, .holdElapsed(press: 1), fnUp]), "none+hold1 startPushToTalk releasePushToTalk")
check("Fn tap too short does nothing", fnRun([fnDown, fnUp, .holdElapsed(press: 1)]), "none+hold1 none none")
check("Fn + O toggles continuous and eats O", fnRun([fnDown, oDown, .holdElapsed(press: 1), oUp, fnUp]), "none+hold1 toggleContinuous+eat none none+eat none")
check("Fn + O auto-repeat is eaten without toggling", fnRun([fnDown, oDown, .keyDown(code: 31, fnDown: true, otherModifiers: false, autorepeat: true), oUp]), "none+hold1 toggleContinuous+eat none+eat none+eat")
check("O released after Fn is still eaten", fnRun([fnDown, oDown, fnUp, oUp]), "none+hold1 toggleContinuous+eat none none+eat")
check("Slow Fn + O switches talk to continuous, release keeps going", fnRun([fnDown, .holdElapsed(press: 1), oDown, oUp, fnUp]), "none+hold1 startPushToTalk toggleContinuous+eat none+eat none")
check("Plain O untouched", fnRun([.keyDown(code: 31, fnDown: false, otherModifiers: false, autorepeat: false), oUp]), "none none")
check("Fn + Delete never opens the microphone", fnRun([fnDown, .keyDown(code: 51, fnDown: true, otherModifiers: false, autorepeat: false), .holdElapsed(press: 1), fnUp]), "none+hold1 none none none")
check("Key while talking is reported", fnRun([fnDown, .holdElapsed(press: 1), .keyDown(code: 123, fnDown: true, otherModifiers: false, autorepeat: false), fnUp]), "none+hold1 startPushToTalk keyWhileTalking releasePushToTalk")
check("Fn with Shift is a chord", fnRun([fnDown, .modifiers(fnDown: true, otherModifiers: true), .holdElapsed(press: 1), fnUp]), "none+hold1 none none none")
check("Fn pressed with Command held is a chord", fnRun([.fn(down: true, otherModifiers: true), fnUp]), "none none")
check("Globe key-down events don't cancel the hold", fnRun([fnDown, .keyDown(code: 179, fnDown: true, otherModifiers: false, autorepeat: false), .holdElapsed(press: 1), fnUp]), "none+hold1 none startPushToTalk releasePushToTalk")
check("Missed release ends the old hold on the next press", fnRun([fnDown, .holdElapsed(press: 1), fnDown, .holdElapsed(press: 1), .holdElapsed(press: 2), fnUp]), "none+hold1 startPushToTalk releasePushToTalk+hold2 none startPushToTalk releasePushToTalk")
check("Missed release seen in other flags", fnRun([fnDown, .holdElapsed(press: 1), .modifiers(fnDown: false, otherModifiers: true)]), "none+hold1 startPushToTalk releasePushToTalk")
check("Reset releases a held talk", fnRun([fnDown, .holdElapsed(press: 1), .reset, fnUp]), "none+hold1 startPushToTalk releasePushToTalk none")
check("Fn + Control + O is not continuous", fnRun([fnDown, .keyDown(code: 31, fnDown: true, otherModifiers: true, autorepeat: false)]), "none+hold1 none")
let nDown = FnGesture.Event.keyDown(code: 45, fnDown: true, otherModifiers: false, autorepeat: false), nUp = FnGesture.Event.keyUp(code: 45)
check("Fn + N toggles notes and eats N", fnRun([fnDown, nDown, .holdElapsed(press: 1), nUp, fnUp]), "none+hold1 toggleNotes+eat none none+eat none")
check("Fn + N while talking toggles notes without a release", fnRun([fnDown, .holdElapsed(press: 1), nDown, nUp, fnUp]), "none+hold1 startPushToTalk toggleNotes+eat none+eat none")
check("Plain N untouched", fnRun([.keyDown(code: 45, fnDown: false, otherModifiers: false, autorepeat: false), nUp]), "none none")
let rDown = FnGesture.Event.keyDown(code: 15, fnDown: true, otherModifiers: false, autorepeat: false), rUp = FnGesture.Event.keyUp(code: 15)
check("Fn + V is not a shortcut; V reaches the app", fnRun([fnDown, .keyDown(code: 9, fnDown: true, otherModifiers: false, autorepeat: false), .keyUp(code: 9), fnUp]), "none+hold1 none none none")
check("Fn + R press and release drive command mode", fnRun([fnDown, rDown, .keyDown(code: 15, fnDown: true, otherModifiers: false, autorepeat: true), fnUp, rUp]), "none+hold1 commandPress+eat none+eat none commandRelease+eat")
check("Reset while R is held releases command mode", fnRun([fnDown, rDown, .reset]), "none+hold1 commandPress+eat commandRelease")
let techWords: (String) -> Bool = { ["the","we","run","on","pods","list","all","push","to","today","it","check","in","with"].contains($0.lowercased()) }
check("Learns two heard words retyped as one", Corrections.learned(inserted: "We run cube CTL on all pods.", field: "We run kubectl on all pods.", isWord: techWords)?.spoken ?? "-", "cube CTL")
check("Learned merge keeps the written word", Corrections.learned(inserted: "Push it to get hub today.", field: "Push it to GitHub today.", isWord: techWords)?.written ?? "-", "GitHub")
check("A paste run into the text before isn't a correction", Corrections.learned(inserted: "How's it going today?", field: "That part is doneHow's it going today?", isWord: { _ in false })?.written ?? "-", "-")
check("A paste run into a number isn't a correction", Corrections.learned(inserted: "Cool, that works fine.", field: "Order 10Cool, that works fine.", isWord: { _ in false })?.written ?? "-", "-")
check("A paste run into the text after isn't a correction", Corrections.learned(inserted: "Send it to the team", field: "Send it to the teamwork list", isWord: { _ in false })?.written ?? "-", "-")
check("A deleted word isn't a merge", Corrections.learned(inserted: "Check in with the team today.", field: "Check in with team today.", isWord: { _ in false })?.written ?? "-", "-")
// Everyday comparisons on the Analytics page
check("Ideas prefer a few of something", TimeBack.ideas(for: 65 * 60).map { "\($0.count) \($0.label)" }.joined(separator: ", "), "6 10-minute meditations, 3 power naps, 2 sitcom episodes")
check("No ideas under a coffee", String(TimeBack.ideas(for: 90).isEmpty), "true")
check("Next goal is the first not yet reached", "\(TimeBack.nextGoal(after: 15 * 60).activity.one) \(Int(TimeBack.nextGoal(after: 15 * 60).secondsToGo))", "power nap 300")
check("Next goal past the longest asks for one more", String(TimeBack.nextGoal(after: 100 * 3600).count), "2")
check("Shelf passed and next", "\(TimeBack.shelf(words: 30_000).passed?.title ?? "-") / \(TimeBack.shelf(words: 30_000).next?.title ?? "-")", "The Old Man and the Sea / The Great Gatsby")
check("Shelf counts times over", String(TimeBack.shelf(words: 600).times), "2")
check("Year forecast waits a week", String(TimeBack.perYear(secondsSaved: 600, daysTracked: 3) == nil), "true")
check("Year forecast", String(Int(TimeBack.perYear(secondsSaved: 700, daysTracked: 7) ?? 0)), "36500")
check("Pace likeness", TimeBack.paceLikeness(155), "Right about an audiobook narrator's pace")
if failures > 0 { exit(1) }
print("All core checks passed.")
