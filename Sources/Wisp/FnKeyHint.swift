import AppKit
import SwiftUI

/// macOS's own use of the Fn/Globe key (Keyboard settings → "Press 🌐 key to").
/// Anything but Do Nothing fires when Fn is released on its own, so every push-to-talk release would also
/// open the emoji picker, switch the input source or start Apple's dictation.
enum FnKeySetting: Equatable {
    case doNothing, changeInputSource, emoji, appleDictation, systemDefault

    static var current: FnKeySetting {
        // Written by System Settings; missing until the person changes it, and the default is an action.
        guard let value = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int else { return .systemDefault }
        switch value {
        case 0: return .doNothing
        case 1: return .changeInputSource
        case 2: return .emoji
        case 3: return .appleDictation
        default: return .systemDefault
        }
    }

    var conflict: String? {
        switch self {
        case .doNothing: return nil
        case .changeInputSource: return "Releasing Fn also switches your input source."
        case .emoji: return "Releasing Fn also opens the emoji picker."
        case .appleDictation: return "Fn also starts Apple’s dictation."
        case .systemDefault: return "Releasing Fn may also open a macOS action, like the emoji picker."
        }
    }

    /// Settings → "Keep Fn for Wisp" (on): Wisp swallows the Fn key's own events, so macOS's Fn action doesn't fire.
    static let keepKey = "keepFnForWisp"
    static var keepForWisp: Bool { UserDefaults.standard.object(forKey: keepKey) as? Bool ?? true }

    static func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}

/// Shown while Fn can't work (no Accessibility) or its macOS action would fight push-to-talk. Rechecks every two seconds, so it goes away once fixed.
struct FnKeyHint: View {
    @ViewState private var setting = FnKeySetting.current
    @ViewState private var trusted = Insertion.trusted
    @AppStorage(FnKeySetting.keepKey) private var keep = true

    var body: some View {
        Group {
            if !trusted {
                HStack(spacing: 4) {
                    Label("Fn can’t start dictation until Accessibility is on for Wisp.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Button("Turn it on") { Insertion.requestPermission() }.buttonStyle(.plain).foregroundStyle(WispStyle.accent)
                }
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            } else if !keep, let conflict = setting.conflict {
                VStack(alignment: .leading, spacing: 4) {
                    Label(conflict, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    HStack(spacing: 4) {
                        Text("Set “Press 🌐 key to” to Do Nothing.").foregroundStyle(.secondary)
                        Button("Open Keyboard Settings") { FnKeySetting.openKeyboardSettings() }
                            .buttonStyle(.plain).foregroundStyle(WispStyle.accent)
                    }
                }
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            while !Task.isCancelled {
                let now = FnKeySetting.current
                if now != setting { setting = now }
                if Insertion.trusted != trusted { trusted = Insertion.trusted }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
