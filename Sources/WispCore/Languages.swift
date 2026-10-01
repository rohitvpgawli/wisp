import Foundation

/// Choosing between recognizers running side by side, one per language the person speaks.
public enum Languages {
    /// How much more confident another language must be before the live view switches to it, so it doesn't flicker.
    public static let switchMargin = 0.05
    public static let maxSelected = 2

    /// The recognizer to show live: stays with `leader` unless another is clearly more confident.
    public static func leader(confidences: [Double?], current: Int) -> Int {
        guard let best = bestIndex(confidences) else { return current }
        let held = confidences.indices.contains(current) ? confidences[current] : nil
        guard let held else { return best }
        return (confidences[best] ?? 0) > held + switchMargin ? best : current
    }
    /// The recognizer whose version of a finished sentence to insert: the most confident one that heard words.
    public static func bestIndex(_ confidences: [Double?]) -> Int? {
        confidences.indices.filter { confidences[$0] != nil }.max { (confidences[$0] ?? 0) < (confidences[$1] ?? 0) }
    }
    /// Character-weighted mean confidence, or nil when nothing was heard.
    public static func mean(_ parts: [(confidence: Double, characters: Int)]) -> Double? {
        let weight = parts.reduce(0) { $0 + $1.characters }
        guard weight > 0 else { return nil }
        return parts.reduce(0) { $0 + $1.confidence * Double($1.characters) } / Double(weight)
    }
}
