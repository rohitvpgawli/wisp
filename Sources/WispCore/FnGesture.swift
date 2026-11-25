import Foundation

/// The Fn dictation gestures, as a pure state machine fed by keyboard events:
/// hold Fn (alone) to talk and release to insert; Fn + O starts or stops continuous dictation; Fn + N starts or stops the notetaker;
/// Fn + V pastes the last dictation; Fn + R starts command mode (hold R to talk, or tap it).
/// A short wait after Fn goes down lets a chord (Fn + O, Fn + N, Fn + Delete, Fn + arrows) claim Fn before the microphone opens.
public struct FnGesture: Equatable {
    public enum Phase: Equatable { case idle, pending, dictating, used }
    public enum Action: Equatable {
        case none
        case startPushToTalk
        case releasePushToTalk
        /// Another key went down while Fn was held for dictation: Fn was probably meant as a modifier.
        case keyWhileTalking
        case toggleContinuous
        case toggleNotes
        case pasteLast
        /// Fn + R went down: command mode starts. Its key-up sends `.commandRelease`, so holding R works like push-to-talk.
        case commandPress
        case commandRelease
    }
    public enum Event: Equatable {
        /// Fn went down or up (a flagsChanged event for the Fn/Globe key). `otherModifiers`: ⌃, ⌥, ⌘ or ⇧ also held.
        case fn(down: Bool, otherModifiers: Bool)
        /// Another modifier changed while Fn may be held.
        case modifiers(fnDown: Bool, otherModifiers: Bool)
        case keyDown(code: Int64, fnDown: Bool, otherModifiers: Bool, autorepeat: Bool)
        case keyUp(code: Int64)
        /// The hold delay ran out for the press numbered `press`.
        case holdElapsed(press: Int)
        /// The event tap stopped or the Mac is going to sleep.
        case reset
    }
    public struct Result: Equatable {
        public var action: Action = .none
        /// True when the event must not reach the frontmost app (the O of Fn + O, the N of Fn + N).
        public var consume = false
        /// Start the hold delay for this press, then send `.holdElapsed(press:)`.
        public var scheduleHold: Int?
    }

    /// Key codes the Fn/Globe key reports: kVK_Function, and 179 from some Globe keyboards.
    public static let fnKeyCodes: Set<Int64> = [63, 179]
    /// kVK_ANSI_O.
    public static let continuousKeyCode: Int64 = 31
    /// kVK_ANSI_N.
    public static let notesKeyCode: Int64 = 45
    /// kVK_ANSI_V.
    public static let pasteLastKeyCode: Int64 = 9
    /// kVK_ANSI_R.
    public static let commandKeyCode: Int64 = 15
    /// The letters that complete an Fn chord, and what each does on key-down.
    public static let chords: [Int64: Action] = [continuousKeyCode: .toggleContinuous, notesKeyCode: .toggleNotes,
                                                 pasteLastKeyCode: .pasteLast, commandKeyCode: .commandPress]
    /// Chords that also report their key-up.
    public static let releases: [Int64: Action] = [commandKeyCode: .commandRelease]
    public static let holdDelay: TimeInterval = 0.15

    public private(set) var phase: Phase = .idle
    /// The letter of an Fn chord is swallowed until its key-up, including auto-repeats.
    public private(set) var consuming: Int64?
    private var press = 0

    public init() {}

    public mutating func handle(_ event: Event) -> Result {
        var result = Result()
        switch event {
        case .fn(let down, let other):
            if down {
                // A press while not idle means the release was missed; end that hold first.
                if phase == .dictating { result.action = .releasePushToTalk }
                press += 1
                if other { phase = .used } else { phase = .pending; result.scheduleHold = press }
            } else {
                if phase == .dictating { result.action = .releasePushToTalk }
                phase = .idle
            }
        case .modifiers(let fnDown, let other):
            if !fnDown, phase != .idle {
                // Fn's own release was missed but the flags show it is up.
                if phase == .dictating { result.action = .releasePushToTalk }
                phase = .idle
            } else if other && phase == .pending {
                phase = .used
            }
        case .keyDown(let code, let fnDown, let other, let autorepeat):
            if Self.fnKeyCodes.contains(code) { break }
            if code == consuming { result.consume = true; break }
            if let chord = Self.chords[code], fnDown && !other {
                result.consume = true
                consuming = code
                guard !autorepeat else { break }
                phase = .used
                result.action = chord
                break
            }
            guard fnDown else { break }
            switch phase {
            case .pending: phase = .used
            case .dictating: if !autorepeat { result.action = .keyWhileTalking }
            default: break
            }
        case .keyUp(let code):
            if code == consuming {
                consuming = nil
                result.consume = true
                result.action = Self.releases[code] ?? .none
            }
        case .holdElapsed(let number):
            if phase == .pending && number == press { phase = .dictating; result.action = .startPushToTalk }
        case .reset:
            if phase == .dictating { result.action = .releasePushToTalk }
            phase = .idle
            if let code = consuming, let release = Self.releases[code], result.action == .none { result.action = release }
            consuming = nil
        }
        return result
    }
}
