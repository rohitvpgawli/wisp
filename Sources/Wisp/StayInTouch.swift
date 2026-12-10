import SwiftUI

/// An optional email sign-up, shown once after the practice dictation works. Nothing is sent unless the person types an
/// address and presses Keep me posted. It joins the Wisp list on quietmachines.fyi (the same list as the website's form),
/// which covers emails about Wisp only. The box for news about other Quiet Machines apps starts unticked: that's a
/// separate consent under Canada's anti-spam law, and the server only records it when the box is ticked.
enum StayInTouch {
    static let doneKey = "stayInTouchDone"
    static let endpoint = URL(string: "https://quietmachines.fyi/wisp/api/waitlist")!

    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !text.contains(" ")
    }

    static func join(email: String, otherApps: Bool) async -> Bool {
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let body = ["email": email, "source": "app-onboarding", "studio_opt_in": otherApps ? "on" : ""]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return reply["ok"] as? Bool == true
    }
}

struct StayInTouchCard: View {
    @ViewState private var email = ""
    @ViewState private var otherApps = false
    @ViewState private var phase: Phase = UserDefaults.standard.bool(forKey: StayInTouch.doneKey) ? .hidden : .idle
    enum Phase { case idle, sending, joined, failed, hidden }

    var body: some View {
        switch phase {
        case .hidden: EmptyView()
        case .joined:
            Label("You’re on the list. We’ll email you when Wisp has something new.", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12)).foregroundStyle(.green)
        default: form
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Get Wisp updates by email").font(.system(size: 12, weight: .medium))
                Text("Optional").font(.system(size: 11)).foregroundStyle(.tertiary)
                Spacer()
                Button("No thanks") { dismiss() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("you@example.com", text: $email).textFieldStyle(.roundedBorder).textContentType(.emailAddress)
                    .onSubmit { send() }
                Button(phase == .sending ? "Adding…" : "Keep me posted") { send() }
                    .buttonStyle(SoftButtonStyle(prominent: true))
                    .disabled(phase == .sending || !StayInTouch.looksLikeEmail(email.trimmingCharacters(in: .whitespaces)))
            }
            Toggle("Also tell me about other Quiet Machines apps", isOn: $otherApps).toggleStyle(.checkbox).font(.system(size: 11))
            Text(phase == .failed ? "That didn’t go through. Check your connection and try again."
                 : "From Quiet Machines (One Trinity Consulting Inc., Vancouver, BC). Unsubscribe from any email. Only your address is sent, nothing you dictate.")
                .font(.system(size: 10.5)).foregroundStyle(phase == .failed ? .orange : .secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(WispStyle.line, lineWidth: 1))
    }

    private func send() {
        let address = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard phase != .sending, StayInTouch.looksLikeEmail(address) else { return }
        phase = .sending
        Task {
            let ok = await StayInTouch.join(email: address, otherApps: otherApps)
            phase = ok ? .joined : .failed
            if ok { UserDefaults.standard.set(true, forKey: StayInTouch.doneKey) }
        }
    }

    private func dismiss() {
        UserDefaults.standard.set(true, forKey: StayInTouch.doneKey)
        withAnimation { phase = .hidden }
    }
}
