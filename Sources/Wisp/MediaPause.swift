import AppKit
import CoreServices
import WispCore

/// Pauses Music and Spotify while Wisp listens (dictation or meeting notes) and resumes what it paused once nothing is
/// listening any more; a player the person paused or stopped meanwhile is left alone. Apple Events, sent off the main
/// thread with a 1 s timeout. macOS asks once per app before Wisp may control it (Automation), and never in the middle
/// of a dictation: listening only uses apps already allowed, and an app not yet asked is asked a few seconds after it
/// ends. Approach adapted from BetterWispr's `MediaPauser` (Apache-2.0).
@MainActor final class MediaPause {
    static let shared = MediaPause()
    static let enabledKey = "pauseMusic"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) == nil || UserDefaults.standard.bool(forKey: enabledKey) }

    enum Player: String, CaseIterable, Sendable {
        case music = "com.apple.Music", spotify = "com.spotify.client"
        /// The Apple Event suite of each app's play and pause commands.
        var suite: String { self == .music ? "hook" : "spfy" }
    }

    /// Who is listening now ("dictation", "notes"); music stays paused while any is.
    private var holders: Set<String> = []
    private var paused: [Player] = []
    /// Pause and resume run one after another, so a quick dictation can't resume before its pause landed.
    private var chain: Task<Void, Never>?
    private var asking: Task<Void, Never>?

    func hold(_ holder: String) {
        guard !holders.contains(holder) else { return }
        let first = holders.isEmpty
        holders.insert(holder)
        asking?.cancel(); asking = nil
        guard first, Self.enabled else { return }
        run {
            let now = await Task.detached(priority: .userInitiated) { Player.allCases.filter { AppleEvents.isPlaying($0) && AppleEvents.send("Paus", to: $0) } }.value
            self.paused += now
            if !now.isEmpty { Log.app.info("Paused \(now.map(\.rawValue).joined(separator: ", "), privacy: .public) while listening") }
        }
    }

    func release(_ holder: String) {
        guard holders.remove(holder) != nil, holders.isEmpty else { return }
        run {
            let players = self.paused
            self.paused = []
            guard !players.isEmpty else { return }
            _ = await Task.detached(priority: .userInitiated) { players.filter { AppleEvents.isPaused($0) && AppleEvents.send("Play", to: $0) } }.value
        }
        guard Self.enabled else { return }
        // Wait until the last words have landed: a permission alert takes focus.
        asking = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, self.holders.isEmpty else { return }
            await Self.askPermission()
        }
    }

    /// Asks macOS for permission to control the players that are open and haven't been asked yet (Settings, and after listening).
    static func askPermission() async {
        await Task.detached(priority: .utility) { for player in Player.allCases { AppleEvents.ask(player) } }.value
    }

    private func run(_ work: @escaping @MainActor () async -> Void) {
        let previous = chain
        chain = Task { await previous?.value; await work() }
    }
}

/// The few Apple Events `MediaPause` needs, built by hand (no AppleScript compiling). Each refuses to launch an app that
/// isn't open, and never shows a permission alert unless asked to (`ask`).
private enum AppleEvents {
    static func target(_ player: MediaPause.Player) -> NSAppleEventDescriptor? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty else { return nil }
        return NSAppleEventDescriptor(bundleIdentifier: player.rawValue)
    }

    /// Whether Wisp may control the app, asking with a system alert only when `ask` and macOS hasn't asked before.
    static func allowed(_ target: NSAppleEventDescriptor, ask: Bool) -> Bool {
        guard let desc = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask) == noErr
    }

    static func ask(_ player: MediaPause.Player) {
        guard let target = target(player) else { return }
        _ = allowed(target, ask: true)
    }

    static func isPlaying(_ player: MediaPause.Player) -> Bool { state(player) == code("kPSP") }
    static func isPaused(_ player: MediaPause.Player) -> Bool { state(player) == code("kPSp") }

    /// The app's `player state` property.
    private static func state(_ player: MediaPause.Player) -> FourCharCode? {
        guard let specifier = NSAppleEventDescriptor.record().coerce(toDescriptorType: code("obj ")) else { return nil }
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: code("prop")), forKeyword: code("want"))
        specifier.setDescriptor(.null(), forKeyword: code("from"))
        specifier.setDescriptor(NSAppleEventDescriptor(enumCode: code("prop")), forKeyword: code("form"))
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: code("pPlS")), forKeyword: code("seld"))
        return reply("core", "getd", to: player, object: specifier)?.paramDescriptor(forKeyword: code("----"))?.enumCodeValue
    }

    /// Sends a command in the player's own suite ("Paus", "Play"); true when it was delivered.
    static func send(_ id: String, to player: MediaPause.Player) -> Bool { reply(player.suite, id, to: player) != nil }

    private static func reply(_ suite: String, _ id: String, to player: MediaPause.Player, object: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor? {
        guard let target = target(player), allowed(target, ask: false) else { return nil }
        let event = NSAppleEventDescriptor(eventClass: code(suite), eventID: code(id), targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object, forKeyword: code("----")) }
        return try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1)
    }

    private static func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}
