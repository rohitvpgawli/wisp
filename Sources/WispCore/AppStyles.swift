import Foundation

/// How a sentence ends in an app. Chat messages read better without a closing period; commands in a terminal read
/// better lower-cased and without one.
public enum AppStyle: String, Codable, CaseIterable, Sendable {
    case standard, casual, code

    /// The style's name in Settings.
    public var name: String {
        switch self {
        case .standard: "Standard"
        case .casual: "Casual"
        case .code: "Code"
        }
    }

    /// One short sentence in Settings saying what the style does.
    public var detail: String {
        switch self {
        case .standard: "Your sentences as Wisp writes them."
        case .casual: "No closing period, like a chat message."
        case .code: "No closing period and a lowercase start, for commands."
        }
    }
}

/// Per-app sentence styles: which style an app starts with, and how a sentence is shaped for it.
public enum AppStyles {
    /// Terminals start in Code style.
    static let terminals = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
        "org.alacritty", "io.alacritty", "co.zeit.hyper",
    ]
    /// Editors use Code style only through `isCodeApp`, where on-screen names are matched; they keep Standard by default.
    static let editors = [
        "com.todesktop.230313mzl4w4u92", "com.microsoft.VSCode", "com.apple.dt.Xcode", "dev.zed.Zed", "com.exafunction.windsurf",
        "com.jetbrains.", "com.sublimetext.", "com.panic.Nova", "com.google.android.studio",
    ]
    /// Chat apps start in Casual style.
    static let chats = [
        "com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "desktop.WhatsApp", "com.hnc.Discord",
        "ru.keepcoder.Telegram", "org.telegram.desktop", "com.facebook.archon",
    ]
    /// Abbreviations that end in a period but not a sentence.
    static let abbreviations: Set<String> = ["etc.", "vs.", "inc.", "ltd.", "jr.", "sr.", "dr.", "mr.", "mrs.", "ms.", "st."]

    /// The style an app starts with, matched by bundle ID prefix. Anything not listed is Standard.
    public static func defaultStyle(forBundleID id: String) -> AppStyle {
        if terminals.contains(where: { id.hasPrefix($0) }) { return .code }
        if chats.contains(where: { id.hasPrefix($0) }) { return .casual }
        return .standard
    }

    /// Editors and terminals, where names on screen are matched (feature 4).
    public static func isCodeApp(_ id: String) -> Bool {
        (terminals + editors).contains { id.hasPrefix($0) }
    }

    /// The sentence shaped for the style, and whether a closing period was dropped (so the next sentence in the same
    /// field can put it back: "Sounds good" + "See you at 3" → "Sounds good. See you at 3").
    public static func shape(_ text: String, style: AppStyle) -> (text: String, droppedPeriod: Bool) {
        guard style != .standard else { return (text, false) }
        var output = text
        var dropped = false
        let trailing = text.reversed().prefix(while: { $0 == " " || $0 == "\t" }).count
        let body = text.dropLast(trailing)
        if body.last == ".", !body.hasSuffix(".."), let lastWord = body.split(whereSeparator: \.isWhitespace).last,
           !lastWord.dropLast().contains(Character(".")), !abbreviations.contains(lastWord.lowercased()) {
            output = String(body.dropLast()) + String(text.suffix(trailing))
            dropped = true
        }
        if style == .code { output = lowercasedFirstWord(output) }
        return (output, dropped)
    }

    /// Lower-cases the first letter when the first word is Title case ("Git" → "git"). Words like "I", "API", "iOS" and
    /// "GitHub" keep their case, since only a plain Title-case word is a capital that came from the start of a sentence.
    private static func lowercasedFirstWord(_ text: String) -> String {
        var chars = Array(text)
        guard let start = chars.firstIndex(where: { !$0.isWhitespace }) else { return text }
        let word = chars[start...].prefix(while: { $0.isLetter })
        guard word.count >= 2, word.first?.isUppercase == true, word.dropFirst().allSatisfy({ $0.isLowercase }) else { return text }
        chars[start] = Character(String(chars[start]).lowercased())
        return String(chars)
    }
}
