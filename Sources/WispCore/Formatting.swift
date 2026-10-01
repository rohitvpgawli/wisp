import Foundation

public enum Formatting {
    /// Deliberately narrow English rules. No inferred dates, tone changes, or paraphrasing.
    public static func clean(_ input: String) -> String {
        var text = input
        text = text.replacingOccurrences(of: "(?i)\\b(?:um|uh|umm|uhh)\\b[, ]*", with: "", options: .regularExpression)
        text = transform(text, pattern: "(?i)\\b([0-9]{3,4})\\s*(a\\.?m\\.?|p\\.?m\\.?)(?![a-z])") { groups in
            guard let digits = Int(groups[1]), (1...12).contains(digits / 100), (0...59).contains(digits % 100) else { return groups[0] }
            return String(format: "%d:%02d %@", digits / 100, digits % 100, groups[2].lowercased().hasPrefix("a") ? "AM" : "PM")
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
            return "$\(amount)"
        }
        let day = "Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday"
        text = text.replacingOccurrences(of: "(?i)\\b(?:\(day))[,]? (?:scratch that|no wait|I mean)[,]? (\(day))\\b", with: "$1", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func number(_ input: String) -> Int? {
        let small = ["zero":0,"one":1,"two":2,"three":3,"four":4,"five":5,"six":6,"seven":7,"eight":8,"nine":9,"ten":10,"eleven":11,"twelve":12,"thirteen":13,"fourteen":14,"fifteen":15,"sixteen":16,"seventeen":17,"eighteen":18,"nineteen":19,"twenty":20,"thirty":30,"forty":40,"fifty":50,"sixty":60,"seventy":70,"eighty":80,"ninety":90]
        let tokens = input.lowercased().replacingOccurrences(of: "-", with: " ").split(separator: " ").map(String.init).filter { $0 != "and" }
        var total = 0; var group = 0; var previous: Int?
        for word in tokens {
            if word == "hundred" {
                guard (1...9).contains(group), previous != nil else { return nil }; group *= 100; previous = nil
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
