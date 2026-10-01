import AppKit
import ApplicationServices
import Carbon

@MainActor final class Insertion {
    struct Destination {
        let pid: pid_t
        let name: String
        let element: AXUIElement?
    }
    typealias ClipboardItems = [[(NSPasteboard.PasteboardType, Data)]]
    /// The person's clipboard while a restore is pending, and the change count of the text Wisp put there.
    private static var pendingRestore: (items: ClipboardItems, version: Int)?
    static var trusted: Bool { AXIsProcessTrusted() }
    static func requestPermission() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
    static func capture() -> Destination? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        // Electron and Chromium only build their accessibility tree when asked; without this the focused element is nil.
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &value)
        let element = value.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        return Destination(pid: app.processIdentifier, name: app.localizedName ?? "App", element: element)
    }
    static func insert(_ text: String, into destination: Destination?) throws {
        guard trusted else {
            // Shows macOS's own prompt, which registers this exact build in the Accessibility list.
            requestPermission()
            throw failure("Turn on Wisp in the Accessibility prompt, then dictate again. Your text is safe—copy it below.")
        }
        try verify(destination)
        // Paste preserves editor semantics in Chrome, Electron, and native editors.
        let board = NSPasteboard.general
        // If our previous paste is still on the clipboard, the person's real clipboard is the one saved then.
        let previous: ClipboardItems
        if let pending = pendingRestore, board.changeCount == pending.version { previous = pending.items }
        else {
            previous = board.pasteboardItems?.map { item in
                item.types.compactMap { type -> (NSPasteboard.PasteboardType, Data)? in item.data(forType: type).map { (type, $0) } }
            } ?? []
        }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Ask clipboard managers not to record dictated text.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        board.writeObjects([item])
        let version = board.changeCount
        pendingRestore = (previous, version)
        // A private source does not inherit modifiers the user is physically holding.
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            throw failure("Could not create the paste event. Use Copy instead.")
        }
        down.flags = .maskCommand; up.flags = .maskCommand
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        Log.insertion.info("Paste posted to \(destination?.name ?? "unknown", privacy: .public)")
        // Restore only if nothing else (including a newer paste) has modified the clipboard in the meantime.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard pendingRestore?.version == version else { return }
            pendingRestore = nil
            guard board.changeCount == version else { return }
            board.clearContents()
            let items = previous.map { entries in
                let item = NSPasteboardItem()
                for (type, data) in entries { item.setData(data, forType: type) }
                return item
            }
            board.writeObjects(items)
        }
    }
    /// The same app must still be frontmost. The focused element is compared only when both
    /// snapshots expose one, because Chromium and many web editors don't report it reliably.
    private static func verify(_ destination: Destination?) throws {
        guard let destination, let current = capture(), current.pid == destination.pid else {
            throw failure("You switched apps before Wisp could type. Your text is safe—copy it below.")
        }
        if let original = destination.element, let focused = current.element, !CFEqual(original, focused) {
            throw failure("The cursor moved to a different field. Your text is safe—copy it below.")
        }
        if let focused = current.element ?? destination.element, isSecure(focused) {
            throw failure("Wisp does not insert into password fields.")
        }
    }
    private static func isSecure(_ element: AXUIElement) -> Bool {
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        return subrole as? String == kAXSecureTextFieldSubrole as String
    }
    /// Shortcut keys may still be held after Space is released; a paste sent then would arrive as ⌃⌥⌘V.
    static func waitForModifierRelease() async {
        let held: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
        for _ in 0..<40 {
            if CGEventSource.flagsState(.combinedSessionState).intersection(held).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }
    /// Removes `piece` from just before the cursor, only after confirming through Accessibility that it is exactly
    /// the text Wisp typed there. Anything less certain changes nothing and throws.
    static func removeLast(_ piece: String, from destination: Destination) throws {
        guard trusted else { throw failure("Enable Accessibility so Wisp can remove text.") }
        try verify(destination)
        guard let element = capture()?.element else { throw failure("Couldn’t check this field, so nothing was removed.") }
        var value: CFTypeRef?
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success, let text = value as? String,
              AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success, let range,
              CFGetTypeID(range) == AXValueGetTypeID() else { throw failure("Couldn’t check this field, so nothing was removed.") }
        var caret = CFRange()
        guard AXValueGetValue(range as! AXValue, .cfRange, &caret), caret.length == 0 else { throw failure("Text is selected, so nothing was removed.") }
        let length = (piece as NSString).length
        let field = text as NSString
        guard caret.location >= length, caret.location <= field.length,
              field.substring(with: NSRange(location: caret.location - length, length: length)) == piece else {
            throw failure("The text before your cursor changed, so nothing was removed.")
        }
        var target = CFRange(location: caret.location - length, length: length)
        guard let selection = AXValueCreate(.cfRange, &target),
              AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, selection) == .success else {
            throw failure("This app doesn’t allow removing text, so nothing changed.")
        }
        // Confirm the app actually selected exactly that text before deleting it.
        var check: CFTypeRef?
        var selected = CFRange()
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &check) == .success, let check,
              AXValueGetValue(check as! AXValue, .cfRange, &selected), selected.location == target.location, selected.length == target.length else {
            throw failure("This app doesn’t allow removing text, so nothing changed.")
        }
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Delete), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Delete), keyDown: false) else { return }
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        Log.insertion.info("Removed the last sentence from \(destination.name, privacy: .public)")
    }
    /// The current text of the field a sentence was typed into, when the app exposes it.
    static func text(of destination: Destination) -> String? {
        guard trusted, let element = destination.element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
    /// Whether two snapshots point at the same text field in the same app.
    static func sameField(_ a: Destination, _ b: Destination) -> Bool {
        guard a.pid == b.pid else { return false }
        switch (a.element, b.element) {
        case let (x?, y?): return CFEqual(x, y)
        case (nil, nil): return true
        default: return false
        }
    }
    static func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    private static func failure(_ message: String) -> NSError { NSError(domain: "Wisp", code: 2, userInfo: [NSLocalizedDescriptionKey: message]) }
}
