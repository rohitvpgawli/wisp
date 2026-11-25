import Foundation

/// Apps that take calls, recognized by the bundle ID of the process using the microphone, so Wisp can offer to take
/// notes when one starts. Some audio runs in helpers: Chrome's are `com.google.Chrome.helper…`, Safari's web pages use
/// `com.apple.WebKit.GPU`, and FaceTime calls run in `avconferenced`. Matched by prefix, each mapped to its app.
public enum CallApps {
    /// A call app or browser: its name, the bundle ID of the app itself (for its icon and windows), and whether it's a browser.
    public struct App: Equatable, Sendable {
        public let name: String
        public let id: String
        public let browser: Bool
    }

    static let apps: [(prefix: String, name: String, id: String)] = [
        ("us.zoom.", "Zoom", "us.zoom.xos"), ("com.microsoft.teams", "Teams", "com.microsoft.teams2"),
        ("com.apple.FaceTime", "FaceTime", "com.apple.FaceTime"), ("com.apple.avconferenced", "FaceTime", "com.apple.FaceTime"),
        ("com.tinyspeck.slackmacgap", "Slack", "com.tinyspeck.slackmacgap"), ("net.whatsapp.", "WhatsApp", "net.whatsapp.WhatsApp"),
        ("desktop.WhatsApp", "WhatsApp", "desktop.WhatsApp"), ("com.hnc.Discord", "Discord", "com.hnc.Discord"),
        ("com.cisco.webexmeetingsapp", "Webex", "com.cisco.webexmeetingsapp"), ("com.webex.meetingmanager", "Webex", "com.webex.meetingmanager"),
        ("Cisco-Systems.Spark", "Webex", "Cisco-Systems.Spark"), ("org.whispersystems.signal-desktop", "Signal", "org.whispersystems.signal-desktop"),
        ("ru.keepcoder.Telegram", "Telegram", "ru.keepcoder.Telegram"), ("org.telegram.desktop", "Telegram", "org.telegram.desktop"),
    ]
    /// A browser using the microphone may be on a call (Meet, Teams or Zoom on the web), or doing anything else; its
    /// window titles tell which (`call(app:titles:)`).
    static let browsers: [(prefix: String, name: String, id: String)] = [
        ("com.google.Chrome", "Chrome", "com.google.Chrome"), ("com.apple.Safari", "Safari", "com.apple.Safari"),
        ("com.apple.WebKit.GPU", "Safari", "com.apple.Safari"), ("company.thebrowser.", "Arc", "company.thebrowser.Browser"),
        ("com.microsoft.edgemac", "Edge", "com.microsoft.edgemac"), ("com.brave.Browser", "Brave", "com.brave.Browser"),
        ("org.mozilla.firefox", "Firefox", "org.mozilla.firefox"), ("com.vivaldi.Vivaldi", "Vivaldi", "com.vivaldi.Vivaldi"),
        ("com.operasoftware.Opera", "Opera", "com.operasoftware.Opera"),
    ]

    /// The call app or browser a process using the microphone belongs to, or nil for anything else (Wisp itself, Siri, a recorder).
    public static func app(forBundleID id: String) -> App? {
        if let app = apps.first(where: { id.hasPrefix($0.prefix) }) { return App(name: app.name, id: app.id, browser: false) }
        if let app = browsers.first(where: { id.hasPrefix($0.prefix) }) { return App(name: app.name, id: app.id, browser: true) }
        return nil
    }

    public static func name(forBundleID id: String) -> String? { app(forBundleID: id)?.name }

    /// Meeting services seen in a browser window's title, e.g. "Meet - Daily Scrum - Google Chrome" or "Huddle with Priya".
    static let services: [(fragment: String, name: String)] = [
        ("Google Meet", "Google Meet"), ("Microsoft Teams", "Teams"), ("Zoom Meeting", "Zoom"), ("Zoom Workplace", "Zoom"),
        ("Zoom", "Zoom"), ("Huddle", "Slack"), ("Webex", "Webex"), ("Whereby", "Whereby"), ("Jitsi Meet", "Jitsi"), ("Discord", "Discord"),
    ]

    /// The meeting service a browser window shows, from its title.
    public static func service(inTitle title: String) -> String? {
        if title.hasPrefix("Meet - ") || title.hasPrefix("Meet – ") || title.hasPrefix("meet.google.com") { return "Google Meet" }
        return services.first { title.contains($0.fragment) }?.name
    }

    /// The call to offer notes for: a call app by its name; a browser by the meeting service one of its windows shows,
    /// nil while none does (it's using the microphone for something else, or the call's tab isn't in front yet).
    /// Without titles (no Accessibility, or no windows reported) a browser is offered as "A call in Chrome?", as before.
    public static func call(app: App, titles: [String]) -> String? {
        guard app.browser else { return app.name }
        guard !titles.isEmpty else { return app.name }
        return titles.lazy.compactMap(service(inTitle:)).first
    }

    /// The offer's question: "Zoom call?", or "A call in Chrome?" when a browser is using the microphone and no meeting page was seen.
    public static func question(app: String) -> String {
        browsers.contains { $0.name == app } ? "A call in \(app)?" : "\(app) call?"
    }
}

/// The calendar event a meeting most likely is, to name its note and give the notes writer the topic and the people.
public enum MeetingEvent {
    public struct Event: Equatable, Sendable {
        public var title: String
        public var start: Date
        public var end: Date
        public var attendees: [String]
        public var allDay: Bool
        public init(title: String, start: Date, end: Date, attendees: [String] = [], allDay: Bool = false) {
            self.title = title; self.start = start; self.end = end; self.attendees = attendees; self.allDay = allDay
        }
    }

    /// People often join a few minutes early or late.
    public static let early: TimeInterval = 10 * 60

    /// An event under way now or starting within 10 minutes, never all-day. With several, one with other people
    /// invited beats one without (a focus block), then the one that started most recently.
    public static func pick(_ events: [Event], at now: Date) -> Event? {
        events.filter { !$0.allDay && $0.start - early <= now && now < $0.end && !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
            .max { a, b in
                if a.attendees.isEmpty != b.attendees.isEmpty { return a.attendees.isEmpty }
                return a.start < b.start
            }
    }

    /// One line for the notes writer: the event's title and up to eight people invited.
    public static func context(_ event: Event) -> String {
        let people = event.attendees.filter { !$0.isEmpty }
        let invited = people.isEmpty ? "" : " Invited: \(people.prefix(8).joined(separator: ", "))\(people.count > 8 ? " and others" : "")."
        return "Calendar event: \(event.title).\(invited)"
    }
}
