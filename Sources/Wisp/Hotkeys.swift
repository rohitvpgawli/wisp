import AppKit
import Carbon
import WispCore

/// Every Wisp shortcut is Fn, alone or with a letter. `FnTap` watches the keyboard; `WispCore.FnGesture` decides.
@MainActor final class Hotkeys {
    static let pushToTalkKey = "Fn"
    static let continuousKeys = ["Fn", "O"]
    static let notesKeys = ["Fn", "N"]
    static let pasteLastKeys = ["Fn", "V"]
    static let commandKeys = ["Fn", "R"]
    static let continuousLabel = continuousKeys.joined(separator: " + ")
    static let notesLabel = notesKeys.joined(separator: " + ")
    static let pasteLastLabel = pasteLastKeys.joined(separator: " + ")
    static let commandLabel = commandKeys.joined(separator: " + ")
    var onPushToTalk: (() -> Void)?
    var onPushToTalkRelease: (() -> Void)?
    var onContinuous: (() -> Void)?
    /// Fn + N starts or stops a meeting.
    var onNotesPress: (() -> Void)?
    var onPasteLast: (() -> Void)?
    /// Command mode works like dictation: tap Fn + R, or hold R while talking.
    var onCommandPress: (() -> Void)?
    var onCommandRelease: (() -> Void)?
    var onCancel: (() -> Void)?
    /// A key was pressed while Fn was held for dictation, e.g. Fn + Delete.
    var onKeyWhileTalking: (() -> Void)?
    private lazy var fnTap = FnTap { [weak self] action in
        guard let self else { return }
        switch action {
        case .startPushToTalk: onPushToTalk?()
        case .releasePushToTalk: onPushToTalkRelease?()
        case .keyWhileTalking: onKeyWhileTalking?()
        case .toggleContinuous: onContinuous?()
        case .toggleNotes: onNotesPress?()
        case .pasteLast: onPasteLast?()
        case .commandPress: onCommandPress?()
        case .commandRelease: onCommandRelease?()
        case .none: break
        }
    }

    func install() {
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) { Task { @MainActor in self?.onCancel?() } }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) { self?.onCancel?() }
            return event
        }
        updateKeyboardTap()
        // Wisp starts before the Accessibility grant on first launch, and the grant can be removed while it runs.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateKeyboardTap() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// True once the Fn shortcuts are being watched.
    var fnShortcutsActive: Bool { fnTap.running }

    private func updateKeyboardTap() {
        if Insertion.trusted {
            if !fnTap.running, fnTap.start() { Log.app.info("Fn shortcuts on") }
        } else if fnTap.running {
            fnTap.stop()
            Log.app.info("Fn shortcuts off: Accessibility is not granted")
        }
    }

    func resetFnGesture() { fnTap.reset() }
}

/// Watches the keyboard for the Fn gestures with a CGEvent tap on its own thread.
/// Every keystroke on the Mac passes through an active tap, so it must never wait on Wisp's main thread:
/// a busy main thread would delay typing everywhere and make macOS disable the tap.
final class FnTap: @unchecked Sendable {
    private let lock = NSLock()
    private var gesture = FnGesture()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private let deliver: @MainActor (FnGesture.Action) -> Void
    private static let otherModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    init(deliver: @escaping @MainActor (FnGesture.Action) -> Void) { self.deliver = deliver }

    var running: Bool { lock.withLock { tap != nil } }

    /// Creates the tap; fails without Accessibility.
    func start() -> Bool {
        guard !running else { return true }
        let mask: CGEventMask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(0) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let consume = Unmanaged<FnTap>.fromOpaque(context).takeUnretainedValue().handle(type, event)
            return consume ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            Log.app.error("Fn shortcuts: the keyboard tap could not be created")
            return false
        }
        lock.withLock { tap = port }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            self?.lock.withLock { self?.runLoop = loop }
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Wisp Fn shortcuts"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        reset()
        let (port, loop) = lock.withLock { () -> (CFMachPort?, CFRunLoop?) in
            defer { tap = nil; runLoop = nil }
            return (tap, runLoop)
        }
        if let port { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        if let loop { CFRunLoopStop(loop) }
    }

    func reset() { apply(.reset) }

    /// Runs on the tap's thread. Returns true to swallow the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            Log.app.error("Fn shortcuts: macOS paused the keyboard tap; turning it back on")
            apply(.reset)
            if let port = lock.withLock({ tap }) { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        case .flagsChanged, .keyDown, .keyUp: break
        default: return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let fnDown = event.flags.contains(.maskSecondaryFn)
        let other = !event.flags.intersection(Self.otherModifiers).isEmpty
        switch type {
        case .flagsChanged where FnGesture.fnKeyCodes.contains(code):
            apply(.fn(down: fnDown, otherModifiers: other))
            // macOS fires "Press 🌐 key to" (emoji picker, input source) when an app sees Fn pressed and released alone.
            // Swallowing Fn's own events keeps that from happening; chords still work because each key event carries the Fn flag.
            return FnKeySetting.keepForWisp
        case .flagsChanged: return apply(.modifiers(fnDown: fnDown, otherModifiers: other))
        case .keyDown: return apply(.keyDown(code: code, fnDown: fnDown, otherModifiers: other, autorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0))
        default: return apply(.keyUp(code: code))
        }
    }

    @discardableResult private func apply(_ event: FnGesture.Event) -> Bool {
        let result = lock.withLock { gesture.handle(event) }
        if let press = result.scheduleHold {
            DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + FnGesture.holdDelay) { [weak self] in
                self?.apply(.holdElapsed(press: press))
            }
        }
        if result.action != .none {
            let action = result.action
            DispatchQueue.main.async { [deliver] in MainActor.assumeIsolated { deliver(action) } }
        }
        return result.consume
    }
}
