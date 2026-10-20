import Foundation

public enum Formatting {
    /// Deliberately narrow English rules. No inferred dates, tone changes, or paraphrasing.
    public static func clean(_ input: String) -> String {
        var text = input
        // A sentence that started with a filler still starts with a capital: "Um, not a lot" → "Not a lot".
        text = transform(text, pattern: "([.!?]\\s+)" + Fillers.pattern.replacingOccurrences(of: "(?i)", with: "(?i:") + ")[,\\s]+([a-z])") { groups in
            groups[1] + groups[2].uppercased()
        }
        // A filler takes its commas with it: "we should, hmm, ship it" → "we should ship it".
        text = text.replacingOccurrences(of: "(?:,\\s*)?" + Fillers.pattern + ",?\\s*", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "^\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(of: " ([,.!?;:])", with: "$1", options: .regularExpression)
        // Stutters: "the the", "I I". Skips words that legitimately repeat ("that that", "had had").
        text = text.replacingOccurrences(of: "(?i)\\b(?!(?:that|had|is|do)\\b)([a-z']+)(?:[ ,]+\\1\\b)+", with: "$1", options: .regularExpression)
        // A full stop after "AM" ends the sentence; only the dotted "a.m." owns its dots, and keeps them.
        let meridiem = "(am|pm|a\\.m\\.?|p\\.m\\.?)(?![a-z])"
        func suffix(_ written: String) -> String { written.contains(".") ? written : written.uppercased() }
        text = transform(text, pattern: "(?i)\\b([0-9]{3,4})\\s*" + meridiem) { groups in
            guard let digits = Int(groups[1]), (1...12).contains(digits / 100), (0...59).contains(digits % 100) else { return groups[0] }
            return String(format: "%d:%02d %@", digits / 100, digits % 100, suffix(groups[2]))
        }
        // "3 30 pm", "3.30pm", "10.30 AM" (how the recognizers sometimes write a time) → "3:30 PM". "3:30 p.m." is already fine.
        text = transform(text, pattern: "(?i)\\b(1[0-2]|[1-9])[ .]([0-5][0-9])\\s*" + meridiem) { groups in
            "\(groups[1]):\(groups[2]) \(suffix(groups[3]))"
        }
        let hours = "one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve"
        let minutes = "ten|fifteen|twenty|thirty|forty|forty five|forty-five|fifty"
        text = transform(text, pattern: "(?i)\\b(\(hours)) (\(minutes)) (am|pm)\\b") { groups in
            guard let hour = number(groups[1]), let minute = number(groups[2]) else { return groups[0] }
            return String(format: "%d:%02d %@", hour, minute, groups[3].uppercased())
        }
        let words = "zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand"
        text = transform(text, pattern: "(?i)\\b((?:\(words))(?:(?:[ -]+(?:\(words)))|(?: and (?=\(words))))*) dollars?\\b") { groups in
            guard let amount = number(groups[1]) else { return groups[0] }
            return "$" + (amount >= 1000 ? amount.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US"))) : "\(amount)")
        }
        // "300 dollars" (digits, as the on-device AI writes them) → "$300"
        text = text.replacingOccurrences(of: "(?i)\\b(\\d[\\d,]*(?:\\.\\d+)?) dollars?\\b", with: "\\$$1", options: .regularExpression)
        // Ordinals under ten read as words, as style guides write them: "5th floor" → "fifth floor". Dates stay digits.
        let month = "January|February|March|April|May|June|July|August|September|October|November|December|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec"
        text = transform(text, pattern: "(?i)(?<!(?:\(month))\\.? )\\b([1-9])(st|nd|rd|th)\\b(?! of (?:\(month))\\b)") { groups in
            let words = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth"]
            let suffixes = ["st", "nd", "rd", "th", "th", "th", "th", "th", "th"]
            guard let n = Int(groups[1]), suffixes[n - 1] == groups[2].lowercased() else { return groups[0] }
            return words[n - 1]
        }
        if let start = text.first, start.isLowercase, input.first.map({ $0.isNumber }) == true { text = start.uppercased() + text.dropFirst() }
        let day = "Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday"
        text = text.replacingOccurrences(of: "(?i)\\b(?:\(day))[,]? (?:scratch that|no wait|I mean)[,]? (\(day))\\b", with: "$1", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Removing a leading "Um," must not leave the sentence starting in lowercase.
        if let first = input.trimmingCharacters(in: .whitespaces).first, first.isUppercase, let start = text.first, start.isLowercase {
            text = start.uppercased() + text.dropFirst()
        }
        return text
    }
    private static func number(_ input: String) -> Int? {
        let small = ["zero":0,"one":1,"two":2,"three":3,"four":4,"five":5,"six":6,"seven":7,"eight":8,"nine":9,"ten":10,"eleven":11,"twelve":12,"thirteen":13,"fourteen":14,"fifteen":15,"sixteen":16,"seventeen":17,"eighteen":18,"nineteen":19,"twenty":20,"thirty":30,"forty":40,"fifty":50,"sixty":60,"seventy":70,"eighty":80,"ninety":90]
        let tokens = input.lowercased().replacingOccurrences(of: "-", with: " ").split(separator: " ").map(String.init).filter { $0 != "and" }
        var total = 0; var group = 0; var previous: Int?
        for word in tokens {
            if word == "hundred" {
                // "three hundred", and "twelve hundred" as people say 1,200.
                guard (1...99).contains(group), previous != nil, total == 0 || group < 10 else { return nil }; group *= 100; previous = nil
            } else if word == "thousand" {
                guard group > 0, total == 0 else { return nil }; total = group * 1000; group = 0; previous = nil
            } else if let value = small[word] {
                if let previous, !(previous >= 20 && previous % 10 == 0 && value > 0 && value < 10) { return nil }
                group += value; previous = value
            } else { return nil }
        }
        return total + group
    }
    private static func transform(_ text: String, pattern: String, replacement: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var output = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let groups = (0..<match.numberOfRanges).map { i in Range(match.range(at: i), in: text).map { String(text[$0]) } ?? "" }
            if let range = Range(match.range, in: output) { output.replaceSubrange(range, with: replacement(groups)) }
        }
        return output
    }
}

/// Hesitation sounds, shared by cleanup and by the live view that crosses them out.
public enum Fillers {
    /// um, umm, uh, uhh, uhm, er, erm, ah, hmm — any elongation. Never part of a hyphenated word ("mm-hmm", "uh-huh").
    public static let pattern = "(?i)(?<![\\w-])(?:u+m+|u+h+m*|e+r+m*|a+h+|h+m+)(?![\\w-])"
    private static let regex = try! NSRegularExpression(pattern: pattern)
    /// Ranges of filler words in `text`, for display.
    public static func ranges(in text: String) -> [Range<String.Index>] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
    }
}
