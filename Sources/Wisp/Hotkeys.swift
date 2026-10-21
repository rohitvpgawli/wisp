import AppKit
import Carbon

/// A global shortcut stored as a Carbon key code and modifier mask.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String
    static let standard = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), key: "Space")
    static let notesStandard = Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey), key: "P")
    static let pasteLastStandard = Shortcut(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey), key: "V")
    static let commandStandard = Shortcut(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey), key: "R")
    private static let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
    private static let names: [Int: String] = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"]

    init(keyCode: UInt32, modifiers: UInt32, key: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.key = key }
    init(event: NSEvent) {
        let flags = event.modifierFlags
        var mask = 0
        if flags.contains(.control) { mask |= controlKey }
        if flags.contains(.option) { mask |= optionKey }
        if flags.contains(.shift) { mask |= shiftKey }
        if flags.contains(.command) { mask |= cmdKey }
        let code = Int(event.keyCode)
        keyCode = UInt32(code); modifiers = UInt32(mask)
        key = Self.names[code] ?? event.charactersIgnoringModifiers?.uppercased() ?? "Key \(code)"
    }
    var symbols: [String] {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        return parts + [key]
    }
    var display: String { symbols.joined() }
    /// Why this combination would get in the way, or nil if it is safe to take globally.
    var problem: String? {
        let code = Int(keyCode)
        let core = modifiers & UInt32(controlKey | optionKey | cmdKey)
        if code == kVK_Escape { return "Esc cancels dictation, so it can’t start it." }
        if Self.functionKeys.contains(code) { return nil }
        if core == 0 { return "Add ⌃, ⌥ or ⌘ so normal typing isn’t captured." }
        if core == UInt32(cmdKey) { return "⌘ shortcuts like ⌘S belong to your apps. Add ⌃ or ⌥." }
        if code == kVK_Space && (modifiers & UInt32(cmdKey) != 0 || core == UInt32(controlKey)) { return "macOS uses this for Spotlight or switching input sources." }
        return nil
    }
}

/// Each global shortcut Wisp owns. The raw value is the Carbon hotkey id.
enum HotkeyAction: UInt32, CaseIterable {
    case dictate = 1, notes = 2, pasteLast = 3, command = 4
    /// What the shortcut does, for "already used for …" messages.
    var purpose: String {
        switch self {
        case .dictate: return "dictation"
        case .notes: return "the notetaker"
        case .pasteLast: return "pasting your last dictation"
        case .command: return "command mode"
        }
    }
}

@MainActor final class Hotkeys {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// The notetaker shortcut starts or stops a meeting on press; it has no hold behavior.
    var onNotesPress: (() -> Void)?
    var onPasteLast: (() -> Void)?
    /// Command mode works like dictation: press to start, hold to talk.
    var onCommandPress: (() -> Void)?
    var onCommandRelease: (() -> Void)?
    var onCancel: (() -> Void)?
    private var refs: [HotkeyAction: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    func install() {
        var events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return noErr }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let hotkeys = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotkeys.handle(hotKeyID.id, pressed: pressed) }
            return noErr
        }, events.count, &events, context, &handler)
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) { Task { @MainActor in self?.onCancel?() } }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) { self?.onCancel?() }
            return event
        }
    }
    private func handle(_ id: UInt32, pressed: Bool) {
        switch HotkeyAction(rawValue: id) {
        case .notes: if pressed { onNotesPress?() }
        case .pasteLast: if pressed { onPasteLast?() }
        case .command: pressed ? onCommandPress?() : onCommandRelease?()
        default: pressed ? onPress?() : onRelease?()
        }
    }
    /// Replaces the shortcut for one action. Returns false when another app already owns the combination.
    func register(_ shortcut: Shortcut, for action: HotkeyAction = .dictate) -> Bool {
        unregister(action)
        var newRef: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x57535031, id: action.rawValue), GetApplicationEventTarget(), 0, &newRef)
        if let newRef { refs[action] = newRef }
        return result == noErr
    }
    func unregister(_ action: HotkeyAction = .dictate) {
        if let ref = refs[action] { UnregisterEventHotKey(ref) }
        refs[action] = nil
    }
}
