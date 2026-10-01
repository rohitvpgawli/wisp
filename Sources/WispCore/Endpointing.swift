import Foundation

/// Decides when hands-free dictation is over. "Evidence" is anything showing the person is still talking:
/// new transcript text, Apple's voice-activity detector, or (only without the detector) level above the noise floor.
public enum Endpointing {
    public enum Decision: Equatable {
        /// Keep listening. `pauseProgress` runs 0→1 as the current pause approaches the stop point.
        case listen(pauseProgress: Double)
        /// The person has paused long enough after speaking.
        case finish
        /// Nothing was said; dismiss without inserting.
        case dismiss
    }
    public static func decide(now: Date, lastEvidence: Date, hasText: Bool, recognizerReadyAt: Date?, held: Bool,
                              pause: TimeInterval, noSpeechTimeout: TimeInterval = 8) -> Decision {
        // Push-to-talk: the release decides, never a pause.
        if held { return .listen(pauseProgress: 0) }
        let silence = max(0, now.timeIntervalSince(lastEvidence))
        guard hasText else {
            // The model may still be loading; only time out once it has been ready long enough to hear something.
            if let ready = recognizerReadyAt, now.timeIntervalSince(ready) > noSpeechTimeout, silence > noSpeechTimeout { return .dismiss }
            return .listen(pauseProgress: 0)
        }
        if silence >= pause { return .finish }
        // Natural gaps between words shouldn't make the indicator flicker.
        let lead = min(0.4, pause / 3)
        return .listen(pauseProgress: min(1, max(0, (silence - lead) / (pause - lead))))
    }
}

/// A level-based speech gate that adapts to steady background noise (fans, hum).
public struct NoiseGate {
    public private(set) var floor = 1.0
    /// How far above the floor (in the 0…1 level scale, ~11 dB) counts as speech.
    public var margin = 0.25
    /// How quickly the floor creeps up when the room gets louder, per update (~20 updates/s).
    public var rise = 0.003
    public init() {}
    public mutating func isSpeech(_ level: Double) -> Bool {
        floor = level < floor ? level : min(1, floor + rise)
        return level > floor + margin
    }
}
