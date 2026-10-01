import os

/// View with: log stream --predicate 'subsystem == "studio.wisp.mac"'
enum Log {
    static let speech = Logger(subsystem: "studio.wisp.mac", category: "speech")
    static let insertion = Logger(subsystem: "studio.wisp.mac", category: "insertion")
    static let app = Logger(subsystem: "studio.wisp.mac", category: "app")
}
