import AppKit
import ApplicationServices
import WispCore

/// Reads the names in the frontmost editor or terminal window, so spoken words can become identifiers that are
/// really on screen ("notes widget dot swift" → `NotesWidget.swift`). Accessibility only; nothing leaves the Mac.
enum ScreenVocabulary {
    /// Most elements visited in one window, so a huge editor can't keep the walk going.
    static let maxElements = 4_000
    /// Most characters collected in one walk.
    static let maxCharacters = 200_000
    /// Longest the walk may run before it returns what it has.
    static let budget: Duration = .milliseconds(300)

    /// Text of the app's focused window, bounded so a large editor can't stall Wisp. Secure fields are skipped.
    /// Walks breadth-first; the result is in the order the elements were visited.
    nonisolated static func visibleText(pid: pid_t) -> [String] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        // Electron editors (Cursor, VS Code) expose their text only once asked, as Insertion does.
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        guard let window = element(app, kAXFocusedWindowAttribute as String) ?? element(app, kAXMainWindowAttribute as String) else {
            return []
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: budget)
        var queue = [window]
        var next = 0
        var characters = 0
        var texts: [String] = []
        while next < queue.count, next < maxElements, characters < maxCharacters, clock.now < deadline {
            let item = queue[next]
            next += 1
            if string(item, kAXSubroleAttribute as String) != (kAXSecureTextFieldSubrole as String) {
                for attribute in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] as [String] {
                    guard characters < maxCharacters, let text = string(item, attribute), !text.isEmpty else { continue }
                    let kept = String(text.prefix(maxCharacters - characters))
                    texts.append(kept)
                    characters += kept.count
                }
            }
            if next < maxElements { queue.append(contentsOf: children(item)) }
        }
        return texts
    }

    /// `ScreenTerms.extract(visibleText(pid:))`, off the main thread.
    static func terms(pid: pid_t) async -> [String] {
        await Task.detached(priority: .userInitiated) { ScreenTerms.extract(ScreenVocabulary.visibleText(pid: pid)) }.value
    }

    /// The UI element behind an attribute (the focused window, say), or nil.
    nonisolated private static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// The visible children of an element, or all of them when it reports none visible.
    nonisolated private static func children(_ item: AXUIElement) -> [AXUIElement] {
        for attribute in [kAXVisibleChildrenAttribute, kAXChildrenAttribute] as [String] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(item, attribute as CFString, &value) == .success,
               let list = value as? [AXUIElement], !list.isEmpty {
                return list
            }
        }
        return []
    }

    /// A string-valued attribute, or nil (numbers, missing attributes and errors all read as nil).
    nonisolated private static func string(_ item: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
