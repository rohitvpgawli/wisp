import Foundation

/// Apps that take calls, recognized by the bundle ID of the process using the microphone, so Wisp can offer to take
/// notes when one starts. Some audio runs in helpers: Chrome's are `com.google.Chrome.helper…`, Safari's web pages use
/// `com.apple.WebKit.GPU`, and FaceTime calls run in `avconferenced`. Matched by prefix.
public enum CallApps {
    static let apps: [(prefix: String, name: String)] = [
        ("us.zoom.", "Zoom"), ("com.microsoft.teams", "Teams"), ("com.apple.FaceTime", "FaceTime"), ("com.apple.avconferenced", "FaceTime"),
        ("com.tinyspeck.slackmacgap", "Slack"), ("net.whatsapp.", "WhatsApp"), ("desktop.WhatsApp", "WhatsApp"), ("com.hnc.Discord", "Discord"),
        ("com.cisco.webexmeetingsapp", "Webex"), ("Cisco-Systems.Spark", "Webex"),
    ]
    /// A browser using the microphone is most likely a call (Meet, Teams or Zoom on the web), but it could be anything.
    static let browsers: [(prefix: String, name: String)] = [
        ("com.google.Chrome", "Chrome"), ("com.apple.Safari", "Safari"), ("com.apple.WebKit.GPU", "Safari"), ("company.thebrowser.", "Arc"),
        ("com.microsoft.edgemac", "Edge"), ("com.brave.Browser", "Brave"), ("org.mozilla.firefox", "Firefox"), ("com.vivaldi.Vivaldi", "Vivaldi"),
        ("com.operasoftware.Opera", "Opera"),
    ]

    /// The call app's name for a process using the microphone, or nil for anything else (Wisp itself, Siri, a recorder).
    public static func name(forBundleID id: String) -> String? {
        (apps + browsers).first { id.hasPrefix($0.prefix) }?.name
    }

    /// The offer's question: "Zoom call?", or "A call in Chrome?" since a browser could be using the microphone for anything.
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
