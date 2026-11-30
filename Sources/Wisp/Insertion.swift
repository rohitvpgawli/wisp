import AppKit
import ApplicationServices
import Carbon

@MainActor final class Insertion {
    struct Destination {
        let pid: pid_t
        let name: String
        let element: AXUIElement?
        /// For per-app styles and on-screen names. Nil for Wisp's own practice field.
        var bundleID: String? = nil
    }
    typealias ClipboardItems = [[(NSPasteboard.PasteboardType, Data)]]
    /// The person's clipboard while a restore is pending, and the change count of the text Wisp put there.
    private static var pendingRestore: (items: ClipboardItems, version: Int)?
    /// True while onboarding's practice field is on screen, so Wisp may type into its own window.
    static var allowsPracticeField = false
    static var trusted: Bool { AXIsProcessTrusted() }
    static func requestPermission() { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
    /// Opens a Privacy & Security pane, e.g. "Privacy_Accessibility" or "Privacy_Microphone".
    static func openPrivacySettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }
    /// A grant stored for an older signature shows as on in System Settings but isn't honored. Clearing it lets this build ask afresh.
    static func resetPermission() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", id]
        do { try process.run(); process.waitUntilExit() } catch { return false }
        Log.app.notice("Reset Accessibility grant: exit \(process.terminationStatus, privacy: .public)")
        guard process.terminationStatus == 0 else { return false }
        requestPermission()
        return true
    }
    static func capture() -> Destination? {
        let me = ProcessInfo.processInfo.processIdentifier
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        // Wisp's own field is pasted into without Accessibility queries, which would wait on our own main thread.
        if app.processIdentifier == me { return allowsPracticeField ? Destination(pid: me, name: "Wisp", element: nil) : nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        // Electron and Chromium only build their accessibility tree when asked; without this the focused element is nil.
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &value)
        let element = value.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        // With nothing else in focus Finder is frontmost (the desktop, a file list); ⌘V there types nothing.
        if app.bundleIdentifier == "com.apple.finder", !(element.map(isTextInput) ?? false) { return nil }
        return Destination(pid: app.processIdentifier, name: app.localizedName ?? "App", element: element, bundleID: app.bundleIdentifier)
    }
    /// A field that takes typed text: a text field or area, or anything whose value can be set.
    private static func isTextInput(_ element: AXUIElement) -> Bool {
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if let role = role as? String, [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(where: { $0 as String == role }) { return true }
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success && settable.boolValue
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
            guard let pending = pendingRestore, pending.version == version else { return }
            pendingRestore = nil
            guard board.changeCount == version else { return }
            board.clearContents()
            let items = pending.items.map { entries in
                let item = NSPasteboardItem()
                for (type, data) in entries { item.setData(data, forType: type) }
                return item
            }
            board.writeObjects(items)
        }
    }
    /// Leaves `text` on the clipboard once the paste in flight is done (instead of the person's earlier clipboard),
    /// so ⌘V pastes the last dictation again. Never sooner: a ⌘V the target app hasn't read yet would paste it.
    static func leaveOnClipboard(_ text: String) {
        let board = NSPasteboard.general
        if let pending = pendingRestore, board.changeCount == pending.version {
            pendingRestore = ([[(.string, Data(text.utf8))]], pending.version)
        } else {
            copy(text)
        }
    }
    /// The frontmost app's selected text, read by sending ⌘C, for apps that don't expose the selection through Accessibility.
    /// The person's clipboard is put back right after. Nil when nothing was selected or the copy didn't happen within 0.5 s.
    static func copySelection() async -> String? {
        guard trusted else { return nil }
        let board = NSPasteboard.general
        let previous: ClipboardItems
        if let pending = pendingRestore, board.changeCount == pending.version { previous = pending.items }
        else {
            previous = board.pasteboardItems?.map { item in
                item.types.compactMap { type -> (NSPasteboard.PasteboardType, Data)? in item.data(forType: type).map { (type, $0) } }
            } ?? []
        }
        let before = board.changeCount
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false) else { return nil }
        down.flags = .maskCommand; up.flags = .maskCommand
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        for _ in 0..<20 where board.changeCount == before { try? await Task.sleep(for: .milliseconds(25)) }
        guard board.changeCount != before else { return nil }
        let text = board.string(forType: .string)
        pendingRestore = nil
        board.clearContents()
        board.writeObjects(previous.map { entries in
            let item = NSPasteboardItem()
            for (type, data) in entries { item.setData(data, forType: type) }
            return item
        })
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= Rewriter.maximumSelection else { return nil }
        Log.insertion.info("Selection read by copying (\(text.count, privacy: .public) characters)")
        return text
    }
    /// The same app must still be frontmost. The focused element is compared only when both
    /// snapshots expose one, because Chromium and many web editors don't report it reliably.
    private static func verify(_ destination: Destination?) throws {
        guard let destination, let current = capture(), current.pid == destination.pid else {
            throw failure("You switched apps before Wisp could type. Your text is safe—copy it below.", code: movedCode)
        }
        if let original = destination.element, let focused = current.element, !CFEqual(original, focused) {
            throw failure("The cursor moved to a different field. Your text is safe—copy it below.", code: movedCode)
        }
        if let focused = current.element ?? destination.element, isSecure(focused) {
            throw failure("Wisp does not insert into password fields.", code: secureCode)
        }
    }
    private static func isSecure(_ element: AXUIElement) -> Bool {
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        return subrole as? String == kAXSecureTextFieldSubrole as String
    }
    /// The focused field's length and selection, so `landed` can tell whether a paste arrived. A paste always moves the
    /// cursor, so the selection catches one that replaced a selection of the same length (seen in TextEdit).
    /// Nil when the field doesn't report its text (ChatGPT's prompt reported no focused element), which means "can't tell".
    struct FieldState: Equatable { let length: Int; let selection: CFRange?
        static func == (a: FieldState, b: FieldState) -> Bool {
            a.length == b.length && a.selection?.location == b.selection?.location && a.selection?.length == b.selection?.length
        }
    }
    static func fieldState() -> FieldState? {
        guard let element = capture()?.element else { return nil }
        var count: CFTypeRef?, length: Int?
        if AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count) == .success, let count = count as? Int { length = count }
        else {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success, let text = value as? String { length = (text as NSString).length }
        }
        guard let length else { return nil }
        var range: CFTypeRef?, selection = CFRange()
        let hasSelection = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success && range.map { CFGetTypeID($0) == AXValueGetTypeID() && AXValueGetValue($0 as! AXValue, .cfRange, &selection) } == true
        return FieldState(length: length, selection: hasSelection ? selection : nil)
    }
    /// The character just before the cursor (or selection) in the captured field, so a new session's first sentence
    /// can be spaced from text already there. Nil when the field doesn't report its text or the cursor is at the start.
    static func characterBeforeCursor(in destination: Destination) -> Character? {
        guard let element = destination.element else { return nil }
        var range: CFTypeRef?, selection = CFRange()
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success, let range,
              CFGetTypeID(range) == AXValueGetTypeID(), AXValueGetValue(range as! AXValue, .cfRange, &selection), selection.location > 0 else { return nil }
        // Ask for just that character; a long document's whole value is only read when the app doesn't support it.
        var target = CFRange(location: selection.location - 1, length: 1), piece: CFTypeRef?
        if let parameter = AXValueCreate(.cfRange, &target),
           AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &piece) == .success,
           let text = piece as? String, let last = text.last { return last }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success, let text = value as? NSString,
              selection.location <= text.length else { return nil }
        return text.substring(with: text.rangeOfComposedCharacterSequence(at: selection.location - 1)).last
    }
    /// Whether a paste visibly arrived: the field's length or selection changed within `timeout`. Nil when it can't be checked.
    /// A paste is handled asynchronously by the target app, so this polls briefly instead of reading once.
    /// Checked across apps with `-WispPasteTest` (docs/go-live-checklist.md, section 2).
    static func landed(before: FieldState?, timeout: Duration = .milliseconds(800)) async -> Bool? {
        guard let before else { return nil }
        let clock = ContinuousClock(), deadline = clock.now + timeout
        while clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            guard let now = fieldState() else { return nil }
            if now != before { return true }
        }
        return false
    }
    /// Wait for shortcut modifiers to clear before posting the paste.
    static func waitForModifierRelease() async {
        let held: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift, .maskSecondaryFn]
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
    /// Error codes `verify` uses, so a refused sentence can say why: the person moved on, or the field is a password field.
    static let movedCode = 4, secureCode = 3
    private static func failure(_ message: String, code: Int = 2) -> NSError { NSError(domain: "Wisp", code: code, userInfo: [NSLocalizedDescriptionKey: message]) }
}
