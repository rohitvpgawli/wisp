#if DEBUG
import AppKit
import Carbon

/// `-WispPasteTest <report file>`: pastes a marker sentence into real apps through `Insertion`, and compares what
/// `Insertion.landed` concluded with the truth, read back by ⌘A ⌘C. A landed paste is undone with ⌘Z; nothing is sent.
/// Needs Accessibility, so run it as the signed app: `open -n dist/Wisp.app --args -WispPasteTest /tmp/report.txt`.
@MainActor enum PasteTest {
    struct Target { let name: String; let bundle: String; let open: URL?; var selectAll = false }
    static func run(report path: String) async {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("WispPasteTest", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func file(_ name: String, _ text: String) -> URL { let url = folder.appendingPathComponent(name); try? text.write(to: url, atomically: true, encoding: .utf8); return url }
        let targets: [Target] = [
            Target(name: "TextEdit (native text view)", bundle: "com.apple.TextEdit", open: file("textedit.txt", "")),
            Target(name: "TextEdit, replacing a selection of the same length", bundle: "com.apple.TextEdit", open: file("replace.txt", "Wisp paste test 0000."), selectAll: true),
            Target(name: "Safari textarea", bundle: "com.apple.Safari", open: file("textarea.html", "<textarea id=t style='width:600px;height:200px'></textarea><script>t.focus()</script>")),
            Target(name: "Safari contenteditable", bundle: "com.apple.Safari", open: file("editable.html", "<div id=e contenteditable style='width:600px;height:200px;border:1px solid'></div><script>e.focus()</script>")),
            Target(name: "Cursor editor (Electron)", bundle: "com.todesktop.230313mzl4w4u92", open: file("cursor.txt", "")),
            Target(name: "Claude prompt (Electron)", bundle: "com.anthropic.claudefordesktop", open: nil),
            Target(name: "ChatGPT prompt", bundle: "com.openai.codex", open: nil),
            Target(name: "Terminal prompt", bundle: "com.apple.Terminal", open: nil),
        ]
        let saved = NSPasteboard.general.pasteboardItems?.map { item in item.types.compactMap { t in item.data(forType: t).map { (t, $0) } } } ?? []
        var lines: [String] = []
        for target in targets { lines.append(await check(target)) }
        // Secure Keyboard Entry: Terminal reads it at launch, so relaunch Terminal with it on, test, then restore it.
        let terminal = UserDefaults(suiteName: "com.apple.Terminal")
        let before = terminal?.object(forKey: "SecureKeyboardEntry")
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").forEach { $0.terminate() }
        try? await Task.sleep(for: .seconds(2))
        terminal?.set(true, forKey: "SecureKeyboardEntry"); terminal?.synchronize()
        lines.append(await check(Target(name: "Terminal with Secure Keyboard Entry", bundle: "com.apple.Terminal", open: nil)))
        lines.append(await check(Target(name: "TextEdit while Terminal has Secure Keyboard Entry", bundle: "com.apple.TextEdit", open: file("textedit2.txt", ""))))
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").forEach { $0.terminate() }
        try? await Task.sleep(for: .seconds(1))
        if let before { terminal?.set(before, forKey: "SecureKeyboardEntry") } else { terminal?.removeObject(forKey: "SecureKeyboardEntry") }
        terminal?.synchronize()
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects(saved.map { entries in let item = NSPasteboardItem(); for (t, d) in entries { item.setData(d, forType: t) }; return item })
        let text = lines.joined(separator: "\n")
        print(text)
        try? text.write(toFile: path, atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
    private static func check(_ target: Target) async -> String {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.bundle) else { return "\(target.name): not installed" }
        let config = NSWorkspace.OpenConfiguration(); config.activates = true
        if let url = target.open { _ = try? await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config) }
        else { _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: config) }
        try? await Task.sleep(for: .seconds(3))
        NSRunningApplication.runningApplications(withBundleIdentifier: target.bundle).first?.activate()
        try? await Task.sleep(for: .seconds(1))
        let marker = "Wisp paste test \(Int.random(in: 1000...9999))."
        // As in a real session: the target is captured when speech starts, seconds before the paste.
        _ = Insertion.capture()
        try? await Task.sleep(for: .seconds(1.5))
        guard let destination = Insertion.capture() else { return "\(target.name): no destination (frontmost \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"))" }
        var role: CFTypeRef?
        if let element = destination.element { AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) }
        let secure = IsSecureEventInputEnabled()
        if target.selectAll { key(kVK_ANSI_A, .maskCommand); try? await Task.sleep(for: .milliseconds(300)) }
        let before = Insertion.fieldState()
        do { try Insertion.insert(marker, into: destination) } catch { return "\(target.name): insert refused: \(error.localizedDescription)" }
        let landed = await Insertion.landed(before: before)
        try? await Task.sleep(for: .seconds(1))
        // The truth: select all in the field and copy it.
        NSPasteboard.general.clearContents()
        key(kVK_ANSI_A, .maskCommand); try? await Task.sleep(for: .milliseconds(250))
        key(kVK_ANSI_C, .maskCommand); try? await Task.sleep(for: .milliseconds(400))
        let copied = NSPasteboard.general.string(forType: .string) ?? ""
        let truth = copied.contains(marker)
        let after = Insertion.fieldState()
        if truth { key(kVK_ANSI_Z, .maskCommand); try? await Task.sleep(for: .milliseconds(300)); key(kVK_RightArrow, []) }
        let verdict = landed == nil ? (truth ? "can't tell, counted as landed (correct)" : "can't tell, counted as landed (WRONG: text didn't land)")
            : landed == true ? (truth ? "landed (correct)" : "landed (WRONG)") : (truth ? "didn't land (WRONG: false alarm)" : "didn't land (correct)")
        return "\(target.name) [\(destination.name), role \(role as? String ?? "none"), length \(before.map { "\($0.length)" } ?? "n/a"), secure input \(secure), after \(after.map { "\($0.length)" } ?? "n/a"), read back \(copied.prefix(60).debugDescription)]: \(verdict)"
    }
    private static func key(_ code: Int, _ flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: false) else { return }
        down.flags = flags; up.flags = flags
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
    }
}
#endif
