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
if failures > 0 { exit(1) }
print("All core checks passed.")
