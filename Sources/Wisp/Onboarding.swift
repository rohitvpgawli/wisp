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
            else {
                // The window's minimum size comes from here; without a floor the guide was measured at zero width.
                OnboardingView(model: model).transition(.opacity)
                    .frame(minWidth: OnboardingView.minSize.width, minHeight: OnboardingView.minSize.height)
            }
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
    case welcome, email, permissions, speech, practice, done
}

/// First run: what Wisp does, the required email (StayInTouch.swift), permissions, offline model setup, a real dictation into
/// a field, then every shortcut at a glance. The step is saved, so quitting halfway resumes where the person left off.
struct OnboardingView: View {
    /// The guide's own window size. It's laid out to fit without scrolling; `AppDelegate` sizes the window to it.
    static let windowSize = CGSize(width: 760, height: 640)
    static let minSize = CGSize(width: 680, height: 600)
    @ObservedObject var model: Model
    @ViewState private var step: OnboardingStep
    @ViewState private var forward = true
    @ViewState private var microphone = Permissions.microphone
    @ViewState private var accessibility = Insertion.trusted
    @ViewState private var askedAccessibility = false
    @ViewState private var resetNotice = ""
    @ViewState private var speech: SpeechAssets.State = .checking
    @ViewState private var installedLanguages: [String]?
    @ViewState private var speechAttempt = 0
    @ViewState private var startedAccurateDownload = false
    @ObservedObject private var accurate = AccurateModel.shared
    private let startDownloads: Bool
    @ViewState private var practice = ""
    @FocusState private var practiceFocused: Bool
    @ViewState private var email = ""
    @ViewState private var emailState: EmailState = .idle
    @FocusState private var emailFocused: Bool
    private enum EmailState { case idle, sending, rejected }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let stepKey = "onboardingStep"

    private struct SpeechRequest: Equatable {
        let languages: [String]
        let attempt: Int
    }

    init(model: Model, step: OnboardingStep? = nil) {
        self.model = model
        startDownloads = step == nil
        let savedStep = OnboardingStep(rawValue: UserDefaults.standard.integer(forKey: Self.stepKey))
        // Older versions could reach practice before the required models were installed.
        var start = step ?? (savedStep == .practice ? .speech : savedStep) ?? .welcome
        // The email is required: a guide resumed past that step without one (saved by an older version) goes back to it.
        if step == nil, start.rawValue > OnboardingStep.email.rawValue, !StayInTouch.hasEmail { start = .email }
        _step = ViewState(initialValue: start)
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
        // Both granted while on this step: move on by itself, after a beat to see the checkmarks.
        .onChange(of: microphone == .authorized && accessibility) { was, now in
            guard !was, now, step == .permissions else { return }
            Task { try? await Task.sleep(for: .seconds(0.9)); if step == .permissions { go(to: .speech) } }
        }
    }

    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private var page: some View {
        VStack(spacing: 26) {
            // The last page is the fullest (every shortcut), so it goes without the tile to fit the window.
            if step != .done { hero }
            VStack(spacing: 10) {
                Text(title).font(.system(size: 28, weight: .semibold)).tracking(-0.6)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            switch step {
            case .welcome: welcome
            case .email: emailStep
            case .permissions: permissions
            case .speech: speechModel
            case .practice: practiceArea
            case .done: allSet
            }
        }.frame(maxWidth: 500).padding(.horizontal, 40)
    }

    private var title: String {
        switch step {
        case .welcome: return "Talk instead of type."
        case .email: return "Your email"
        case .permissions: return "Two quick permissions"
        case .speech: return "Your language"
        case .practice: return "Try it now"
        case .done: return "You’re all set."
        }
    }

    private var subtitle: String {
        switch step {
        case .welcome: return "Speak in any app and Wisp types what you said where your cursor is. It takes about a minute to set up."
        case .email: return "Enter your email to set up Wisp."
        case .permissions: return "Wisp needs your microphone to hear you, and Accessibility to type into your apps."
        case .speech: return "Speech models download once and run offline on this Mac."
        case .practice: return "Hold Fn, say a sentence, then release Fn to type it into the box below."
        case .done: return "Wisp lives in your menu bar and the notch. Here’s everything it does from the keyboard."
        }
    }

    @ViewBuilder private var hero: some View {
        switch step {
        case .welcome: Image(nsImage: Brand.logo(size: 84)).frame(width: 84, height: 84).accessibilityHidden(true)
        case .email: tile("envelope")
        case .permissions: tile(microphone == .authorized && accessibility ? "checkmark.shield" : "hand.raised")
        case .speech: tile(speech == .ready ? "checkmark.bubble" : "waveform")
        case .practice: tile(practiceDone ? "checkmark" : "mic")
        case .done: tile("checkmark")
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
            row(icon: "text.cursor", title: "Dictate in any app", detail: "Hold Fn, speak, and let go. Your words land where your cursor is.") {
                Keycap(label: Hotkeys.pushToTalkKey)
            }
            Divider().padding(.leading, 52)
            row(icon: "note.text", title: "Notes for your calls", detail: "Both sides of a meeting, transcribed and summarized for you to review.") {
                keys(Hotkeys.notesKeys)
            }
            Divider().padding(.leading, 52)
            row(icon: "lock.shield", title: "Just you and your Mac", detail: "Speech is transcribed on this Mac. Dictation audio is never stored.") { EmptyView() }
        }
    }

    /// Required: Continue stays off until the address looks right, then sends it (StayInTouch.submit). A refused address
    /// stays here to be fixed; no connection keeps it on this Mac to send later and moves on.
    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("you@example.com", text: $email).textFieldStyle(.roundedBorder).textContentType(.emailAddress)
                .font(.system(size: 14)).focused($emailFocused).disabled(emailState == .sending)
                .onSubmit { submitEmail() }
            Text(emailState == .rejected ? "That address didn’t work. Check it and try again." : "We’ll email you about Wisp updates, nothing else.")
                .font(.system(size: 12)).foregroundStyle(emailState == .rejected ? Color.orange : Color.secondary)
            Text("From Quiet Machines (One Trinity Consulting Inc., Vancouver, BC). Unsubscribe from any email. Only your address is sent, nothing you dictate.")
                .font(.system(size: 10.5)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .onAppear { emailFocused = true }
        .onChange(of: email) { _, _ in if emailState == .rejected { emailState = .idle } }
    }

    private var emailReady: Bool { emailState != .sending && StayInTouch.looksLikeEmail(StayInTouch.normalized(email)) }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                row(icon: "mic", title: "Microphone", detail: "Required. Wisp listens only while you dictate.") {
                    if microphone == .authorized { allowed }
                    else { Button(microphone == .notDetermined ? "Allow" : "Open Settings") { Task { microphone = await Permissions.requestMicrophone() ? .authorized : Permissions.microphone } }.buttonStyle(SoftButtonStyle()) }
                }
                Divider().padding(.leading, 52)
                row(icon: "cursorarrow.rays", title: "Type into your apps", detail: "Accessibility lets Wisp use the Fn shortcuts and paste at your cursor.") {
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
        let request = SpeechRequest(languages: model.languages, attempt: speechAttempt)
        return card {
            row(icon: "globe", title: "Languages", detail: model.languages.count > 1 ? "Wisp picks the right one for each sentence." : "Add a second if you switch between two.") {
                LanguagePicker(model: model)
            }
            Divider().padding(.leading, 52)
            row(icon: "arrow.down.circle", title: "Speech model", detail: speechDetail) {
                switch speech {
                case .checking: ProgressView().controlSize(.small)
                case .ready: allowed
                case .needsDownload: Button("Download") { speechAttempt += 1 }.buttonStyle(SoftButtonStyle())
                case .downloading(let progress):
                    HStack(spacing: 8) {
                        ProgressView(value: progress).frame(width: 90).controlSize(.small)
                        Text(progress.formatted(.percent.precision(.fractionLength(0)))).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                    }
                case .unsupported: Text("Unavailable").font(.system(size: 11)).foregroundStyle(.orange)
                case .failed: Button("Try again") { speechAttempt += 1 }.buttonStyle(SoftButtonStyle())
                }
            }
            Divider().padding(.leading, 52)
            row(icon: "sparkles", title: "Accurate model (optional)", detail: accurate.detail) {
                AccurateModelControl(accurate: accurate)
            }
        }
        .task(id: request) { await prepareSpeech(request.languages) }
        .onAppear {
            guard startDownloads, !startedAccurateDownload else { return }
            startedAccurateDownload = true
            if accurate.enabled && accurate.state == .notInstalled { accurate.download() }
        }
    }

    private var canContinueFromSpeech: Bool {
        guard installedLanguages == model.languages else { return false }
        switch accurate.state {
        case .downloading, .loading: return false
        default: return true
        }
    }

    private var navigationDisabled: Bool { (step == .speech && !canContinueFromSpeech) || (step == .email && !emailReady) }

    private var speechDetail: String {
        switch speech {
        case .checking: return "Checking this Mac…"
        case .ready: return "Installed. Dictation works offline."
        case .needsDownload: return "Downloads once from Apple."
        case .downloading: return "Downloading from Apple. Continue when it’s ready."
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
            FnKeyHint().padding(.horizontal, 4)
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
            Label(model.phase == .finishing ? "Inserting…" : "Listening. Release Fn when you’re done.", systemImage: "waveform")
                .foregroundStyle(WispStyle.accent)
        } else {
            HStack(spacing: 6) {
                Text("Hold").foregroundStyle(.secondary)
                Keycap(label: Hotkeys.pushToTalkKey)
                Text("and say “Hello from Wisp.” Then release.").foregroundStyle(.secondary)
            }
        }
    }

    private var allSet: some View {
        VStack(alignment: .leading, spacing: 16) {
            card {
                shortcut(icon: "text.cursor", title: "Dictate", detail: "Hold, speak, release.", keys: [Hotkeys.pushToTalkKey])
                Divider().padding(.leading, 52)
                shortcut(icon: "waveform", title: "Hands-free", detail: "Each pause inserts a sentence. Again to stop.", keys: Hotkeys.continuousKeys)
                Divider().padding(.leading, 52)
                shortcut(icon: "wand.and.stars", title: "Rewrite a selection", detail: "Select text, then say how to change it.", keys: Hotkeys.commandKeys)
                Divider().padding(.leading, 52)
                shortcut(icon: "note.text", title: "Meeting notes", detail: "Start or stop the notetaker.", keys: Hotkeys.notesKeys)
            }
        }
    }

    private func shortcut(icon: String, title: String, detail: String, keys names: [String]) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            keys(names)
        }.padding(.horizontal, 15).padding(.vertical, 11)
    }

    private func keys(_ names: [String]) -> some View {
        HStack(spacing: 3) { ForEach(names, id: \.self) { Keycap(label: $0) } }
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
            if step != .welcome {
                Button("Back") { go(to: neighbor(-1)) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Spacer()
            Button(primaryTitle) {
                switch step {
                case .done: finish()
                case .email: submitEmail()
                default: go(to: neighbor(1))
                }
            }
            .buttonStyle(SoftButtonStyle(prominent: true))
            .opacity(navigationDisabled ? 0.45 : 1)
            .disabled(navigationDisabled)
            // In the practice box, Return belongs to the text; in the email field it sends (onSubmit).
            .keyboardShortcut(step == .practice || step == .email || step == .done ? nil : .defaultAction)
        }
        .font(.system(size: 12))
        .overlay { dots }
        .padding(.horizontal, 28).padding(.vertical, 20)
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: return "Get started"
        case .email: return emailState == .sending ? "Adding…" : "Continue"
        case .permissions: return microphone == .authorized && accessibility ? "Continue" : "Skip for now"
        case .practice: return practiceDone ? "Continue" : "Skip"
        case .done: return "Start using Wisp"
        default: return "Continue"
        }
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

    /// The next or previous step, passing over the email step once an address was given (a replayed guide).
    private func neighbor(_ offset: Int) -> OnboardingStep? {
        let target = OnboardingStep(rawValue: step.rawValue + offset)
        if target == .email && StayInTouch.hasEmail && step != .email { return OnboardingStep(rawValue: step.rawValue + 2 * offset) }
        return target
    }

    private func submitEmail() {
        let address = StayInTouch.normalized(email)
        guard step == .email, emailState != .sending, StayInTouch.looksLikeEmail(address) else { return }
        emailState = .sending
        Task {
            let outcome = await StayInTouch.submit(email: address)
            guard step == .email else { return }
            if outcome == .rejected { emailState = .rejected; emailFocused = true }
            else { emailState = .idle; go(to: .permissions) }
        }
    }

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

    private func prepareSpeech(_ languages: [String]) async {
        speech = .checking
        installedLanguages = nil
        let state = await SpeechAssets.state(for: languages)
        guard !Task.isCancelled else { return }
        speech = state
        if state == .ready {
            installedLanguages = languages
            return
        }
        guard startDownloads, state == .needsDownload || state == .downloading(0) else { return }
        speech = .downloading(0)
        do {
            try await SpeechAssets.install(languages) { progress in
                guard !Task.isCancelled, model.languages == languages else { return }
                speech = .downloading(progress)
            }
            let installed = await SpeechAssets.state(for: languages)
            guard !Task.isCancelled else { return }
            if installed == .ready {
                speech = .ready
                installedLanguages = languages
            } else {
                speech = .failed("The speech model isn’t installed yet. Try again.")
            }
        } catch {
            guard !Task.isCancelled else { return }
            Log.speech.error("Speech model download failed: \(error.localizedDescription, privacy: .public)")
            speech = .failed("Download stopped: \(error.localizedDescription)")
        }
    }
}
