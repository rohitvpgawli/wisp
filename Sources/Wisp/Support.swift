import AppKit
import AVFoundation
import MetricKit

/// Crash reports, kept on this Mac only when the person opts in, and the Send Feedback email.
/// Nothing is sent by Wisp: feedback opens a Mail draft the person reads, edits and sends themselves.
@MainActor final class Support: NSObject {
    static let shared = Support()
    static let crashReportsKey = "keepCrashReports"
    static let keep = 10
    static var crashReportsOn: Bool { UserDefaults.standard.bool(forKey: crashReportsKey) }
    /// Set at build time from SUPPORT_EMAIL (scripts/build-app.sh); empty in local builds.
    static var email: String { Bundle.main.object(forInfoDictionaryKey: "WispSupportEmail") as? String ?? "" }
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Wisp/CrashReports", isDirectory: true)

    /// macOS delivers crash and hang reports from earlier runs at launch, and later while running.
    func start() {
        MXMetricManager.shared.add(self)
        save(MXMetricManager.shared.pastDiagnosticPayloads.map { $0.jsonRepresentation() })
    }
    /// Keeps reports that describe a crash or hang, newest `keep` only. Opted out, they're dropped unread.
    private func save(_ payloads: [Data]) {
        guard Self.crashReportsOn, !payloads.isEmpty else { return }
        let files = FileManager.default
        try? files.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        for data in payloads {
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["crashDiagnostics"] != nil || json["hangDiagnostics"] != nil else { continue }
            let stamp = (json["timeStampEnd"] as? String).map { $0.replacingOccurrences(of: ":", with: "-") } ?? ISO8601DateFormatter().string(from: Date())
            try? data.write(to: Self.folder.appendingPathComponent("\(stamp).json"), options: .atomic)
            Log.app.notice("Kept a crash report from \(stamp, privacy: .public)")
        }
        for old in Self.reports().dropFirst(Self.keep) { try? files.removeItem(at: old) }
    }
    /// Saved reports, newest first.
    static func reports() -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return names.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    static func deleteReports() { try? FileManager.default.removeItem(at: folder) }

    /// The facts a bug report needs, without any dictated text or audio.
    static func details(_ model: Model) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
        let mode = model.copyOnly ? "Copy only" : model.reviewFirst ? "Review first" : "Insert as you pause"
        return """
        Wisp \(version)
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(machine())
        Accessibility: \(Insertion.trusted ? "on" : "off") · Microphone: \(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? "on" : "off")
        Mode: \(mode) · Cleanup: \("\(model.cleanupLevel)".capitalized) · Pause: \(String(format: "%.1f", model.pauseDuration)) s
        Languages: \(model.languages.joined(separator: ", ")) · Shortcuts: \(Hotkeys.pushToTalkKey), \(Hotkeys.continuousLabel), \(Hotkeys.notesLabel)
        Crash reports kept: \(crashReportsOn ? "\(reports().count)" : "off")
        """
    }
    private static func machine() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return String(cString: model)
    }
    /// A Mail draft with the details and, if kept, the three newest crash reports attached.
    /// Without a Mail account it falls back to a mailto link (no attachments) and copies the details.
    static func sendFeedback(_ model: Model) {
        let details = details(model)
        let subject = "Wisp feedback"
        let body = "What happened, and what did you expect?\n\n\n\n— Details for troubleshooting (no dictated text or audio) —\n\(details)\n"
        let attachments: [URL] = crashReportsOn ? Array(reports().prefix(3)) : []
        if let mail = NSSharingService(named: .composeEmail), mail.canPerform(withItems: [body]) {
            mail.recipients = email.isEmpty ? [] : [email]
            mail.subject = subject
            mail.perform(withItems: [body as NSString] + attachments.map { $0 as NSURL })
            return
        }
        Insertion.copy(details)
        var parts = URLComponents()
        parts.scheme = "mailto"; parts.path = email
        parts.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        if let url = parts.url { NSWorkspace.shared.open(url) }
    }
}

extension Support: MXMetricManagerSubscriber {
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let data = payloads.map { $0.jsonRepresentation() }
        Task { @MainActor in Support.shared.save(data) }
    }
}
