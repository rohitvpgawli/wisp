import AppKit
import ApplicationServices

/// Reads a text field's whole text through Accessibility, to see what the person typed after a dictated sentence.
@MainActor enum FieldReader {
    /// Bigger fields aren't read: a huge editor would stall Wisp, and a correction is a word in a sentence.
    static let limit = 50_000

    /// The destination field's whole text, or nil (no element, secure field, unreadable, over 50,000 characters).
    static func text(of destination: Insertion.Destination) -> String? {
        guard let element = destination.element else { return nil }
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        if subrole as? String == kAXSecureTextFieldSubrole as String { return nil }
        var count: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count) == .success, let count = count as? Int, count > limit {
            return nil
        }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success, let text = value as? String,
              text.utf16.count <= limit else { return nil }
        return text
    }
}
