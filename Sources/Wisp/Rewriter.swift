import AppKit
import ApplicationServices
import FoundationModels
import WispCore

/// Command mode's rewriter: Apple's on-device model rewrites the selected text as the person instructed.
/// The result is only ever shown for review; nothing is pasted until the person accepts it.
@MainActor final class Rewriter {
    /// Beyond this the rewrite is abandoned and the selection stays as it was.
    nonisolated static let timeout: Duration = .seconds(12)
    /// Longer selections would crowd the model's 4K-token context, so they are not rewritten.
    static let maximumSelection = 8_000
    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    private var warm: LanguageModelSession?

    var isAvailable: Bool { model.availability == .available }

    /// Loads the model ahead of the first command so the rewrite starts sooner.
    func prewarm() {
        guard isAvailable else { return }
        let session = LanguageModelSession(model: model, instructions: CommandMode.instructions)
        session.prewarm()
        warm = session
    }

    /// The rewritten text, or nil to leave the selection alone (unavailable, unsupported language, too slow, or rejected).
    func rewrite(_ selection: String, instruction: String, locale: String) async -> String? {
        guard isAvailable, CommandMode.isInstruction(instruction),
              !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              locale.isEmpty || model.supportsLocale(Locale(identifier: locale)) else { return nil }
        // A fresh session per command keeps an earlier rewrite from steering this one.
        let session = warm ?? LanguageModelSession(model: model, instructions: CommandMode.instructions)
        warm = nil
        defer { prewarm() }
        let prompt = CommandMode.prompt(selection: selection, instruction: instruction)
        let limit = Self.timeout
        let started = ContinuousClock.now
        let output: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let options = GenerationOptions(temperature: 0.3, maximumResponseTokens: 1200)
                return try? await session.respond(to: prompt, options: options).content
            }
            group.addTask { try? await Task.sleep(for: limit); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        let elapsed = ContinuousClock.now - started
        guard let output else {
            Log.speech.notice("Command mode skipped after \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)")
            return nil
        }
        guard let rewrite = CommandMode.accept(reply: output, selection: selection) else {
            Log.speech.notice("Command mode rejected the reply in \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)")
            return nil
        }
        Log.speech.info("Command mode rewrote the selection in \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)")
        return rewrite
    }

    /// The selected text in the destination's field, or nil when nothing is selected, the field is secure, or it can't be read.
    /// Text over `maximumSelection` characters is refused too.
    static func selectedText(in destination: Insertion.Destination) -> String? {
        guard let element = destination.element else { return nil }
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        guard subrole as? String != kAXSecureTextFieldSubrole as String else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value) == .success,
              let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.count <= maximumSelection else { return nil }
        return text
    }
}
