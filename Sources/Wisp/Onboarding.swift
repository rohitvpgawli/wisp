import SwiftUI
import AppKit
import AVFoundation
import WispCore

/// The welcome guide until it's finished, then the workspace.
struct RootView: View {
    @ObservedObject var model: Model
    var body: some View {
        ZStack {
            if model.onboarded { MainView(model: model).transition(.opacity) }
            else { OnboardingView(model: model).transition(.opacity) }
        }.animation(.easeInOut(duration: 0.35), value: model.onboarded)
    }
}

@MainActor enum Permissions {
    static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    /// macOS asks only once. After a refusal, the Microphone pane is the only way back.
    static func requestMicrophone() async -> Bool {
        if microphone == .notDetermined { return await AVCaptureDevice.requestAccess(for: .audio) }
        if microphone != .authorized { Insertion.openPrivacySettings("Privacy_Microphone") }
        return microphone == .authorized
    }
}

enum OnboardingStep: Int, CaseIterable {
    case welcome, permissions, speech, practice
}

/// First run: what Wisp does, the two permissions with live checks, Apple's speech model, then a real dictation into a field.
/// The step is saved, so quitting halfway resumes where the person left off.
struct OnboardingView: View {
    @ObservedObject var model: Model
    @ViewState private var step: OnboardingStep
    @ViewState private var forward = true
    @ViewState private var microphone = Permissions.microphone
    @ViewState private var accessibility = Insertion.trusted
    @ViewState private var askedAccessibility = false
    @ViewState private var resetNotice = ""
    @ViewState private var speech: SpeechAssets.State = .checking
    @ObservedObject private var accurate = AccurateModel.shared
    @ViewState private var practice = ""
    @FocusState private var practiceFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let stepKey = "onboardingStep"

    init(model: Model, step: OnboardingStep? = nil) {
        self.model = model
        _step = ViewState(initialValue: step ?? OnboardingStep(rawValue: UserDefaults.standard.integer(forKey: Self.stepKey)) ?? .welcome)
    }

    var body: some View {
        VStack(spacing: 0) {
            page.id(step).transition(transition).frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(WispStyle.accent)
        .task {
            // System Settings has no callback, so check while the guide is open.
            while !Task.isCancelled {
                refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear { Insertion.allowsPracticeField = false }
    }

    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private var page: some View {
        VStack(spacing: 26) {
            hero
            VStack(spacing: 10) {
                Text(title).font(.system(size: 28, weight: .semibold)).tracking(-0.6)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            switch step {
            case .welcome: welcome
            case .permissions: permissions
            case .speech: speechModel
            case .practice: practiceArea
            }
        }.frame(maxWidth: 500).padding(.horizontal, 40)
    }

    private var title: String {
        switch step {
        case .welcome: return "Talk instead of type."
        case .permissions: return "Two quick permissions"
        case .speech: return "Your language"
        case .practice: return "Try it now"
        }
    }

    private var subtitle: String {
        switch step {
        case .welcome: return "Speak in any app. Each time you pause, Wisp types what you said where your cursor is."
        case .permissions: return "Wisp needs your microphone to hear you, and Accessibility to type into your apps."
        case .speech: return "Apple’s speech model runs on this Mac. It downloads once, then works offline."
        case .practice: return "Press your shortcut, say a sentence, then pause. Wisp types it into the box below."
        }
    }

    @ViewBuilder private var hero: some View {
        switch step {
        case .welcome: Image(nsImage: Brand.logo(size: 84)).frame(width: 84, height: 84).accessibilityHidden(true)
        case .permissions: tile(microphone == .authorized && accessibility ? "checkmark.shield" : "hand.raised")
        case .speech: tile(speech == .ready ? "checkmark.bubble" : "waveform")
        case .practice: tile(practiceDone ? "checkmark" : "mic")
        }
    }

    private func tile(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(WispStyle.accent)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 76, height: 76).background(WispStyle.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 24))
            .accessibilityHidden(true)
    }

    // MARK: Steps

    private var welcome: some View {
        card {
            row(icon: "keyboard", title: "Press to dictate, or hold to talk", detail: "Your shortcut works in every app.") {
                HStack(spacing: 3) { ForEach(model.shortcut.symbols, id: \.self) { Keycap(label: $0) } }
            }
            Divider().padding(.leading, 52)
            row(icon: "text.cursor", title: "One sentence at a time", detail: "Pause, and it lands at your cursor. Keep talking for the next.") { EmptyView() }
            Divider().padding(.leading, 52)
            row(icon: "lock.shield", title: "Just you and your Mac", detail: "Speech is transcribed on this Mac. Dictation audio is never stored.") { EmptyView() }
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                row(icon: "mic", title: "Microphone", detail: "Required. Wisp listens only while you dictate.") {
                    if microphone == .authorized { allowed }
                    else { Button(microphone == .notDetermined ? "Allow" : "Open Settings") { Task { microphone = await Permissions.requestMicrophone() ? .authorized : Permissions.microphone } }.buttonStyle(SoftButtonStyle()) }
                }
                Divider().padding(.leading, 52)
                row(icon: "cursorarrow.rays", title: "Type into your apps", detail: "Accessibility lets Wisp paste at your cursor.") {
                    if accessibility { allowed }
                    else { Button(askedAccessibility ? "Open Settings" : "Allow") { allowAccessibility() }.buttonStyle(SoftButtonStyle()) }
                }
            }
            if askedAccessibility && !accessibility {
                VStack(alignment: .leading, spacing: 6) {
                    Text("In System Settings, switch on Wisp under Accessibility. This window comes back when it’s done.")
                    HStack(spacing: 4) {
                        Text("Already on?")
                        Button("Reset it and ask again") { resetNotice = Insertion.resetPermission() ? "Reset. Switch Wisp on again in System Settings." : "Couldn’t reset. Remove Wisp from the list with −, then add it again." }
                            .buttonStyle(.plain).foregroundStyle(WispStyle.accent)
                    }
                    if !resetNotice.isEmpty { Text(resetNotice) }
                }.font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            } else if microphone == .authorized && accessibility {
                Label("All set.", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(.green).padding(.horizontal, 4)
            }
        }
    }

    private var speechModel: some View {
        card {
            row(icon: "globe", title: "Languages", detail: model.languages.count > 1 ? "Wisp picks the right one for each sentence." : "Add a second if you switch between two.") {
                LanguagePicker(model: model)
            }
            Divider().padding(.leading, 52)
            row(icon: "arrow.down.circle", title: "Speech model", detail: speechDetail) {
                switch speech {
                case .checking: ProgressView().controlSize(.small)
                case .ready: allowed
                case .needsDownload: Button("Download") { Task { await downloadSpeech() } }.buttonStyle(SoftButtonStyle())
                case .downloading(let progress):
                    HStack(spacing: 8) {
                        ProgressView(value: progress).frame(width: 90).controlSize(.small)
                        Text(progress.formatted(.percent.precision(.fractionLength(0)))).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                    }
                case .unsupported: Text("Unavailable").font(.system(size: 11)).foregroundStyle(.orange)
                case .failed: Button("Try again") { Task { await downloadSpeech() } }.buttonStyle(SoftButtonStyle())
                }
            }
            Divider().padding(.leading, 52)
            row(icon: "sparkles", title: "Accurate model (optional)", detail: accurate.detail) {
                AccurateModelControl(accurate: accurate)
            }
        }
        .task(id: model.languages) { await prepareSpeech() }
    }

    private var speechDetail: String {
        switch speech {
        case .checking: return "Checking this Mac…"
        case .ready: return "Installed. Dictation works offline."
        case .needsDownload: return "Downloads once from Apple."
        case .downloading: return "Downloading from Apple. You can keep going."
        case .unsupported: return "Apple can’t transcribe this language on this Mac. Choose another."
        case .failed(let reason): return reason
        }
    }

    private var practiceDone: Bool { !practice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var practiceArea: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $practice).font(.system(size: 14)).scrollContentBackground(.hidden).focused($practiceFocused).padding(10)
                if practice.isEmpty {
                    Text("Your words will appear here…").font(.system(size: 14)).foregroundStyle(.tertiary).padding(.horizontal, 15).padding(.vertical, 10).allowsHitTesting(false)
                }
            }
            .frame(height: 118)
            .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(practiceFocused ? WispStyle.accent.opacity(0.6) : WispStyle.line, lineWidth: 1))
            practiceStatus.font(.system(size: 12)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            HStack {
                Text("Prefer another shortcut?").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                ShortcutRecorder(model: model)
            }.padding(.horizontal, 4)
        }
        .onAppear { Insertion.allowsPracticeField = true; practiceFocused = true }
        .onDisappear { Insertion.allowsPracticeField = false }
        // Keep the box focused so the paste lands in it.
        .onChange(of: model.phase) { _, phase in if phase == .preparing { practiceFocused = true } }
    }

    @ViewBuilder private var practiceStatus: some View {
        if practiceDone {
            Label("It works. Wisp will type like this in any app.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else if !accessibility {
            HStack(spacing: 4) {
                Text("Wisp can’t type yet.").foregroundStyle(.orange)
                Button("Turn on Type into your apps") { go(to: .permissions) }.buttonStyle(.plain).foregroundStyle(WispStyle.accent)
            }
        } else if model.phase == .recovery && !model.isPreview {
            Text(model.message).foregroundStyle(.orange)
        } else if model.active {
            Label("Listening. Pause when you’re done.", systemImage: "waveform").foregroundStyle(WispStyle.accent)
        } else {
            HStack(spacing: 6) {
                Text("Press").foregroundStyle(.secondary)
                HStack(spacing: 3) { ForEach(model.shortcut.symbols, id: \.self) { Keycap(label: $0) } }
                Text("and say “Hello from Wisp.”").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Pieces

    private var allowed: some View {
        Label("Allowed", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).foregroundStyle(.green).font(.system(size: 15))
            .accessibilityLabel("Allowed")
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(WispStyle.line, lineWidth: 1))
    }

    private func row<Trailing: View>(icon: String, title: String, detail: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }.padding(15)
    }

    private var bottomBar: some View {
        HStack {
            if step == .welcome {
                Button("Skip") { finish() }.buttonStyle(.plain).foregroundStyle(.secondary)
            } else {
                Button("Back") { go(to: OnboardingStep(rawValue: step.rawValue - 1)) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Spacer()
            Button(step == .practice ? "Start using Wisp" : "Continue") {
                if step == .practice { finish() } else { go(to: OnboardingStep(rawValue: step.rawValue + 1)) }
            }
            .buttonStyle(SoftButtonStyle(prominent: true))
            // In the practice box, Return belongs to the text.
            .keyboardShortcut(step == .practice ? nil : .defaultAction)
        }
        .font(.system(size: 12))
        .overlay { dots }
        .padding(.horizontal, 28).padding(.vertical, 20)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingStep.allCases, id: \.self) { item in
                Capsule().fill(item == step ? WispStyle.accent : Color.primary.opacity(0.12)).frame(width: item == step ? 18 : 6, height: 6)
            }
        }
        .accessibilityElement().accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
    }

    // MARK: Actions

    private func go(to target: OnboardingStep?) {
        guard let target else { return }
        forward = target.rawValue > step.rawValue
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45)) { step = target }
        UserDefaults.standard.set(target.rawValue, forKey: Self.stepKey)
    }

    private func finish() {
        Insertion.allowsPracticeField = false
        UserDefaults.standard.removeObject(forKey: Self.stepKey)
        model.requestedTab = "Home"
        model.onboarded = true
    }

    private func refreshPermissions() {
        microphone = Permissions.microphone
        let was = accessibility
        accessibility = Insertion.trusted
        // Granted in System Settings: bring the guide back so the next step is right there.
        if !was && accessibility && step == .permissions { NSApp.activate(ignoringOtherApps: true) }
    }

    /// The first ask shows macOS's prompt, which also adds Wisp to the list. After that, go straight to the pane.
    private func allowAccessibility() {
        if askedAccessibility { Insertion.openPrivacySettings("Privacy_Accessibility") } else { Insertion.requestPermission() }
        askedAccessibility = true
    }

    private func prepareSpeech() async {
        speech = .checking
        let state = await SpeechAssets.state(for: model.languages)
        guard !Task.isCancelled else { return }
        speech = state
        // Start right away, so the model is ready by the time they try it.
        if state == .needsDownload || state == .downloading(0) { await downloadSpeech() }
    }

    private func downloadSpeech() async {
        speech = .downloading(0)
        do {
            try await SpeechAssets.install(model.languages) { progress in
                if case .downloading = speech { speech = .downloading(progress) }
            }
            guard !Task.isCancelled else { return }
            speech = await SpeechAssets.state(for: model.languages)
        } catch {
            guard !Task.isCancelled else { return }
            Log.speech.error("Speech model download failed: \(error.localizedDescription, privacy: .public)")
            speech = .failed("Download stopped: \(error.localizedDescription)")
        }
    }
}
