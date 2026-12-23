import Foundation

/// The required email step in the welcome guide (`OnboardingStep.email`). It joins the Wisp list on quietmachines.fyi,
/// the same list as the website's Download box, and the person agrees to one thing only: emails about Wisp updates,
/// nothing else (the one line under the field says so). Only the address is sent, never anything dictated, and there's
/// no other-apps consent here. If the Mac is offline or the site is down, the address is kept on this Mac and sent on
/// a later launch, so nobody is stuck in the guide without a connection.
enum StayInTouch {
    static let endpoint = URL(string: "https://quietmachines.fyi/wisp/api/waitlist")!
    /// Stored as signups.source on the site, so the list itself says what these people agreed to (max 40 characters).
    static let source = "app-onboarding-updates-only"
    /// Set once the site confirmed the address.
    static let joinedKey = "stayInTouchJoined"
    /// An address typed while the site couldn't be reached, waiting to be sent.
    static let pendingKey = "stayInTouchPendingEmail"

    enum Outcome { case saved, rejected, unreachable }

    /// True once the person has given an address, sent or waiting to be sent. The guide skips the step then.
    static var hasEmail: Bool {
        UserDefaults.standard.bool(forKey: joinedKey) || UserDefaults.standard.string(forKey: pendingKey) != nil
    }

    static func normalized(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !text.contains(" "), text.count <= 254 else { return false }
        let domain = parts[1]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
    }

    /// 200 with `{"ok": true}` is saved, 400 means the site refused the address, anything else counts as unreachable.
    static func join(email: String) async -> Outcome {
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["email": email, "source": source])
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .unreachable }
        if status == 400 { return .rejected }
        guard status == 200, let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              reply["ok"] as? Bool == true else { return .unreachable }
        return .saved
    }

    /// Sends the address and records the result. Unreachable keeps it for `sendPending`; rejected keeps nothing.
    static func submit(email: String) async -> Outcome {
        let outcome = await join(email: email)
        let defaults = UserDefaults.standard
        switch outcome {
        case .saved:
            defaults.set(true, forKey: joinedKey)
            defaults.removeObject(forKey: pendingKey)
        case .unreachable:
            defaults.set(email, forKey: pendingKey)
        case .rejected:
            break
        }
        return outcome
    }

    /// At launch: send an address that couldn't go through during the guide. A refused one is dropped.
    static func sendPending() async {
        let defaults = UserDefaults.standard
        guard let email = defaults.string(forKey: pendingKey), !defaults.bool(forKey: joinedKey) else { return }
        switch await join(email: email) {
        case .saved:
            defaults.set(true, forKey: joinedKey)
            defaults.removeObject(forKey: pendingKey)
        case .rejected:
            defaults.removeObject(forKey: pendingKey)
        case .unreachable:
            break
        }
    }
}
