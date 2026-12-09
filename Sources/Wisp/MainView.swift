import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement
import WispCore

enum WispStyle {
    static let accent = Color(red: 0.55, green: 0.46, blue: 0.87)
    static let line = Color.primary.opacity(0.07)
    static let surface = Color(nsColor: .controlBackgroundColor)
    /// The app icon's tile, so the sidebar matches the Dock, Finder and menu bar.
    static let logo = Brand.logo(size: 38)
    /// The house window colours (Perch, Lumen), with a light counterpart since Wisp follows the system.
    static let sidebar = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.125, green: 0.125, blue: 0.133, alpha: 1) : NSColor(srgbRed: 0.949, green: 0.945, blue: 0.957, alpha: 1) })
    static let content = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.098, green: 0.098, blue: 0.106, alpha: 1) : NSColor(srgbRed: 0.988, green: 0.988, blue: 0.992, alpha: 1) })
}

struct MainView: View {
    @ObservedObject var model: Model
    @ObservedObject private var updates = Updates.shared
    @ViewState private var selection = "Home"
    @ViewState private var demo: Model.Phase = .listening
    @ViewState private var microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    @ViewState private var accessibilityAllowed = Insertion.trusted
    @ViewState private var query = ""
    @ViewState private var confirmClear = false
    @ViewState private var copiedEntry: UUID?
    @ViewState private var systemNotice = ""
    static let showsLanguages = true
    @AppStorage(DiagnosticsRecorder.defaultsKey) private var saveDiagnostics = false
    @AppStorage(Support.crashReportsKey) private var keepCrashReports = false
    @AppStorage(MediaPause.enabledKey) private var pauseMusic = true
    @AppStorage(FnKeySetting.keepKey) private var keepFn = true
    @ViewState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    private let tabs = [("Home", "square.grid.2x2"), ("Notes", "note.text"), ("Analytics", "chart.bar.xaxis"), ("History", "clock.arrow.circlepath"), ("Dictionary", "character.book.closed"), ("Snippets", "text.quote"), ("Settings", "slider.horizontal.3"), ("Support", "lifepreserver"), ("Quiet Machines", "square.stack.3d.up")]
    static let noSubscriptions = "F*ck Subscriptions"
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(WispStyle.line).frame(width: 1)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        switch selection {
                        case "Support":
                            pageHeading("Support", "Real people, one email away.")
                            QMSupportPage(accent: WispStyle.accent, accentInk: .white)
                        case "Quiet Machines":
                            pageHeading("More from Quiet Machines", "Two more Mac apps from the people who make Wisp. Each is paid for once.")
                            MoreQuietMachinesPage()
                        case Self.noSubscriptions:
                            pageHeading(Self.noSubscriptions, "Pay once. Keep it for good.")
                            QMNoSubscriptionsPage(accent: WispStyle.accent)
                        case "Notes": NotesPage(library: NotesLibrary.shared, notetaker: model.notetaker) { model.toggleNotes() }
                        case "Analytics": AnalyticsView(model: model)
                        case "History": history
                        case "Dictionary": LibraryView(model: model, snippets: false)
                        case "Snippets": LibraryView(model: model, snippets: true)
                        case "Settings": settings
                        default: home
                        }
                    }
                    .padding(.horizontal, 32).padding(.top, House.topInset).padding(.bottom, 32)
                    .frame(maxWidth: House.contentMaxWidth, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(selection)
            }.background(WispStyle.content)
        }
        // Run under the transparent title bar, like Perch and Lumen: the logo row and page title clear the traffic lights.
        .ignoresSafeArea()
        .frame(minWidth: House.minSize.width, minHeight: House.minSize.height)
        .tint(WispStyle.accent)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshPermissions() }
            .onReceive(model.$requestedTab.compactMap { $0 }) { tab in selection = tab; model.requestedTab = nil }
            .confirmationDialog("Delete all saved dictations?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete history", role: .destructive) { model.saved.history = []; model.persist() }
            } message: { Text("Your dictionary and snippets will stay. This cannot be undone.") }
    }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Image(nsImage: WispStyle.logo).frame(width: 38, height: 38).accessibilityHidden(true)
                Text("Wisp").font(.system(size: 22, weight: .bold))
            }.padding(.horizontal, 18).padding(.top, House.topInset)
            Text("WORKSPACE").font(.system(size: 10.5, weight: .semibold)).tracking(1.4).foregroundStyle(.tertiary)
                .padding(.leading, 22).padding(.top, 30).padding(.bottom, 8)
            VStack(spacing: 2) {
                ForEach(tabs, id: \.0) { title, icon in
                    let selected = selection == title
                    Button { selection = title } label: {
                        HStack(spacing: 11) {
                            Image(systemName: icon).font(.system(size: 14, weight: selected ? .semibold : .regular)).frame(width: 20)
                            Text(title).font(.system(size: 13.5, weight: selected ? .semibold : .regular)).lineLimit(1)
                            Spacer()
                            if title == "History" && !model.saved.history.isEmpty {
                                Text("\(model.saved.history.count)").font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(.tertiary)
                            }
                        }
                        .foregroundStyle(selected ? WispStyle.accent : Color.primary.opacity(0.9))
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? WispStyle.accent.opacity(0.13) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.horizontal, 12)
            Spacer(minLength: 20)
            // Everything stays on this Mac: a quiet note above the footer, out of the way of page actions.
            HStack(spacing: 7) {
                Circle().fill(.green).frame(width: 6, height: 6)
                Text("On-device dictation").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .padding(.leading, 26).padding(.bottom, 10)
            .help("Speech, cleanup and notes run on this Mac. Nothing is sent anywhere.")
            QMSidebarFooter(selected: selection == Self.noSubscriptions, accent: WispStyle.accent) { selection = Self.noSubscriptions }
        }
        .frame(width: House.sidebarWidth).frame(maxHeight: .infinity, alignment: .top)
        .background(WispStyle.sidebar)
    }
    var home: some View {
        VStack(alignment: .leading, spacing: 26) {
            pageHeading(Self.greeting, "Speak naturally. Wisp types for you, or takes the notes.")
            HomeActions(model: model, notetaker: model.notetaker)
            HomeStats(usage: model.saved.usage ?? []) { selection = "Analytics" }
            if !microphoneAllowed || !accessibilityAllowed {
                VStack(alignment: .leading, spacing: 13) {
                    sectionLabel("FINISH SETTING UP")
                    VStack(spacing: 0) {
                        permissionRow("Microphone", detail: "Listen only when you start dictation or notes.", icon: "mic", allowed: microphoneAllowed) {
                            Task { microphoneAllowed = await Permissions.requestMicrophone() }
                        }
                        Divider().padding(.leading, 52)
                        permissionRow("Type into your apps", detail: "Place your words at the cursor.", icon: "cursorarrow.rays", allowed: accessibilityAllowed) { Insertion.requestPermission() }
                    }.premiumCard()
                }
            }
            VStack(alignment: .leading, spacing: 13) {
                sectionLabel("SEE IT IN THE NOTCH")
                notchPreview
            }
        }
    }
    static var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning."
        case 12..<17: return "Good afternoon."
        default: return "Good evening."
        }
    }
    var notchPreview: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.85, green: 0.79, blue: 0.85), Color(red: 0.94, green: 0.84, blue: 0.79), Color(red: 0.82, green: 0.83, blue: 0.93)], startPoint: .topLeading, endPoint: .bottomTrailing)
                // The same header used by the real panel, with no microphone access.
                VStack(spacing: 0) {
                    NotchHeader(phase: demo, level: demo == .listening ? 0.72 : 0, startedAt: Date(), preview: true, cameraWidth: 150, height: 36, shortcut: Hotkeys.pushToTalkKey)
                        .frame(width: 352).background(.black, in: NotchSilhouette()).allowsHitTesting(false)
                    Spacer()
                    VStack(spacing: 7) {
                        Text(previewTitle).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.black.opacity(0.8))
                        Text(previewDetail).font(.system(size: 11)).foregroundStyle(Color.black.opacity(0.55))
                    }.padding(.bottom, 28)
                }
            }.frame(height: 174).clipped()
                .animation(.easeInOut(duration: 0.25), value: demo)
            HStack(spacing: 6) {
                ForEach([Model.Phase.ready, .listening, .finishing, .review], id: \.rawValue) { state in
                    Button { demo = state } label: {
                        Text(state == .ready ? "Idle" : state == .finishing ? "Processing" : state.rawValue)
                            .font(.system(size: 10, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 6)
                            .foregroundStyle(demo == state ? Color.primary : .secondary)
                            .background(demo == state ? Color.primary.opacity(0.07) : .clear, in: Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(demo == state ? .isSelected : [])
                }
                Spacer(minLength: 0)
                Button { model.preview(demo) } label: { HStack(spacing: 5) { Text("Try in notch"); Image(systemName: "arrow.up.right") }.font(.system(size: 10, weight: .medium)) }.buttonStyle(.plain).foregroundStyle(WispStyle.accent).disabled(model.active && !model.isPreview)
            }.padding(12).background(WispStyle.surface)
        }.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).premiumCard(radius: 18)
    }
    var previewTitle: String {
        switch demo { case .ready: return "Out of the way. Until you need it."; case .listening: return "A little space for your voice."; case .finishing: return "The finishing touch."; default: return "Your words. Your last look." }
    }
    var previewDetail: String {
        switch demo { case .ready: return "Wisp stays quiet between dictations."; case .listening: return "A timer, a waveform. Nothing to interrupt your flow."; case .finishing: return "Your text is prepared locally before it lands."; default: return "Review and copy without losing a sentence." }
    }
    func shortcut(_ title: String, detail: String, keys: [String]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 4) { ForEach(keys, id: \.self) { key in Text(key).font(.system(size: 12, weight: .medium, design: .monospaced)).frame(minWidth: key.count > 2 ? 52 : 26).frame(height: 25).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(WispStyle.line, lineWidth: 1)) } }
            Text(title).font(.system(size: 12, weight: .medium))
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func permissionRow(_ title: String, detail: String, icon: String, allowed: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 12, weight: .medium)); Text(detail).font(.system(size: 11)).foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            if allowed { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Enabled") }
            else { Button("Enable", action: action).buttonStyle(SoftButtonStyle()) }
        }.padding(15)
    }
    var history: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) { pageHeading("Your recent words", "Saved on this Mac. Ready when you need them."); Spacer(); if !model.saved.history.isEmpty { Button { confirmClear = true } label: { Image(systemName: "trash").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Clear history") } }
            HStack { Image(systemName: "magnifyingglass").foregroundStyle(.tertiary); TextField("Find a dictation…", text: $query).textFieldStyle(.plain) }.padding(11).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 9))
            if filteredHistory.isEmpty { QuietEmptyState(icon: "text.bubble", title: query.isEmpty ? "Your next thought starts here." : "No matching dictations", detail: query.isEmpty ? "Finished dictations appear here when history is on.\nYour recordings are never saved." : "Try another word or app name.") }
            ForEach(filteredHistory) { entry in
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text(entry.app).font(.system(size: 10, weight: .medium)); Circle().fill(.tertiary).frame(width: 3, height: 3); Text(entry.date, style: .relative).font(.system(size: 10)).foregroundStyle(.tertiary); if let n = entry.sentences, n > 1 { Circle().fill(.tertiary).frame(width: 3, height: 3); Text("\(n) sentences").font(.system(size: 10)).foregroundStyle(.tertiary) }; Spacer(); Button(copiedEntry == entry.id ? "Copied" : "Copy") { Insertion.copy(entry.text); copiedEntry = entry.id }.font(.system(size: 10)).buttonStyle(.plain).foregroundStyle(WispStyle.accent) }
                    Text(entry.text).font(.system(size: 13)).lineSpacing(4).textSelection(.enabled)
                }.padding(18).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(WispStyle.line, lineWidth: 1))
            }
        }
    }
    var filteredHistory: [Entry] { model.saved.history.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) || $0.app.localizedCaseInsensitiveContains(query) } }
    var settings: some View {
        VStack(alignment: .leading, spacing: 22) {
            pageHeading("Make it yours", "Small preferences. A smoother everyday flow.")
            settingsGroup("RECORDING") {
                HStack {
                    settingDescription("Microphone", "Choose where Wisp listens.")
                    Spacer()
                    Picker("Microphone", selection: $model.microphoneUID) {
                        Text("System default").tag("")
                        ForEach(Microphone.available()) { mic in Text(mic.name).tag(mic.id) }
                    }.labelsHidden().frame(maxWidth: 190)
                }.padding(16)
                if Self.showsLanguages {
                    Divider()
                    HStack(alignment: .top) {
                        settingDescription("Languages", model.languages.count > 1 ? "Wisp picks the right one for each sentence." : "Add a second language and Wisp detects which you're speaking.")
                        Spacer()
                        LanguagePicker(model: model)
                    }.padding(16)
                }
                Divider()
                AccurateModelRow()
                Divider()
                HStack {
                    settingDescription("Pause music while you speak", "Pauses Music and Spotify while Wisp listens, in dictation and meeting notes, then plays them again. macOS asks once per app.")
                    Spacer()
                    Toggle("Pause music while you speak", isOn: Binding(get: { pauseMusic }, set: { on in
                        pauseMusic = on
                        if on { Task { await MediaPause.askPermission() } }
                    })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }.padding(16)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        settingDescription("Push to talk", "Hold Fn while speaking. Release it to insert.")
                        Spacer()
                        Keycap(label: Hotkeys.pushToTalkKey)
                    }
                    FnKeyHint()
                }.padding(16)
                Divider()
                settingToggle("Keep Fn for Wisp", "Stops macOS from also opening the emoji picker or switching input source when you release Fn. Fn + letter shortcuts in other apps still work.", value: $keepFn)
                Divider()
                HStack {
                    settingDescription("Continuous dictation", "Press once to start. Pause to insert each sentence, or press again to finish.")
                    Spacer()
                    HStack(spacing: 4) { ForEach(Hotkeys.continuousKeys, id: \.self) { Keycap(label: $0) } }
                }.padding(16)
                Divider()
                HStack {
                    settingDescription("Notetaker", "Press to start or stop the notetaker.")
                    Spacer()
                    HStack(spacing: 4) { ForEach(Hotkeys.notesKeys, id: \.self) { Keycap(label: $0) } }
                }.padding(16)
                Divider()
                HStack {
                    settingDescription("Command mode", "Select text, press Fn + R, and say how to change it: “make this friendlier”, “turn this into a list”. You review the result before it replaces the selection.")
                    Spacer()
                    HStack(spacing: 4) { ForEach(Hotkeys.commandKeys, id: \.self) { Keycap(label: $0) } }
                }.padding(16)
                Divider()
                HStack {
                    settingDescription("Finish after a pause of", "How long Wisp waits after you stop speaking.")
                    Spacer()
                    Slider(value: $model.pauseDuration, in: 1...4, step: 0.5).frame(width: 130).controlSize(.small)
                    Text(String(format: "%.1f s", model.pauseDuration)).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                }.padding(16)
                Divider()
                settingToggle("Sound cues", "A small sound when recording starts and finishes.", value: $model.sound)
            }
            settingsGroup("YOUR WORDS") {
                settingToggle("Review before inserting", "Take a last look in the notch before text lands.", value: $model.reviewFirst)
                Divider()
                settingToggle("Copy only", "Keep text on your clipboard. Paste it yourself.", value: $model.copyOnly)
                Divider()
                settingToggle("Keep last dictation on the clipboard", "After Wisp types, your dictation stays on the clipboard, so ⌘V pastes it again anywhere.", value: $model.copyLast)
                Divider()
                HStack {
                    settingDescription("Cleanup", model.cleanupLevel.detail)
                    Spacer(minLength: 18)
                    Picker("Cleanup", selection: $model.cleanupLevel) {
                        Text("None").tag(Model.CleanupLevel.none)
                        Text("Standard").tag(Model.CleanupLevel.standard)
                        if model.smartCleanupAvailable || model.cleanupLevel == .smart { Text("Smart").tag(Model.CleanupLevel.smart) }
                    }.labelsHidden().pickerStyle(.segmented).fixedSize().controlSize(.small)
                }.padding(16)
                Divider()
                settingToggle("Spoken punctuation", "Say “comma” or “new paragraph” to format text.", value: $model.commands)
                Divider()
                settingToggle("Learn from your corrections", "When you retype a name Wisp got wrong, it’s added to your Dictionary. Only that word is kept.", value: $model.learnCorrections)
                Divider()
                settingToggle("Names on screen", "In code editors and terminals, “notes widget dot swift” becomes NotesWidget.swift when that name is on screen. Read on this Mac, never sent.", value: $model.screenNames)
                Divider()
                AppStylesSettings(model: model)
            }
            settingsGroup("NOTETAKER") { NotetakerSettings(notetaker: model.notetaker) }
            settingsGroup("PRIVACY & SYSTEM") {
                settingToggle("Local history", "Keep your last 100 dictations. Audio is never stored.", value: $model.keepHistory)
                Divider()
                HStack {
                    settingDescription("Save recordings for troubleshooting", "Keeps audio and recognizer logs for your last 20 sessions on this Mac, so missed words can be traced. Off by default.")
                    Spacer(minLength: 18)
                    Button("Show") { NSWorkspace.shared.open(DiagnosticsRecorder.folder) }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(WispStyle.accent)
                        .disabled(!FileManager.default.fileExists(atPath: DiagnosticsRecorder.folder.path))
                    Toggle("Save recordings for troubleshooting", isOn: $saveDiagnostics).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }.padding(16)
                Divider()
                settingToggle("Keep crash reports", "If Wisp crashes, keep Apple’s report on this Mac so you can attach it with Send Feedback. Technical details only, never your words or audio. Nothing is sent automatically.",
                              value: Binding(get: { keepCrashReports }, set: { keepCrashReports = $0; if !$0 { Support.deleteReports() } }))
                Divider()
                HStack {
                    settingDescription("Feedback", "Opens an email to us with your Wisp and macOS versions and settings. No dictated text or audio.")
                    Spacer()
                    Button("Send Feedback…") { Support.sendFeedback(model) }.buttonStyle(SoftButtonStyle())
                }.padding(16)
                Divider()
                HStack {
                    settingDescription("Accessibility", accessibilityAllowed ? "Allow Wisp to insert into other apps." : "Allow Wisp to insert into other apps. Already on in System Settings? Reset clears a grant left by an older copy of Wisp.")
                    Spacer()
                    if !accessibilityAllowed {
                        Button("Reset") { systemNotice = Insertion.resetPermission() ? "Accessibility reset. Switch Wisp on again in System Settings." : "Couldn’t reset. Remove Wisp from the Accessibility list with −, then add it again." }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(WispStyle.accent)
                    }
                    Button(accessibilityAllowed ? "Enabled" : "Enable") { Insertion.requestPermission() }.buttonStyle(SoftButtonStyle()).disabled(accessibilityAllowed)
                }.padding(16)
                Divider()
                settingToggle("Launch at login", "Ready whenever you open your Mac.", value: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if updates.isAvailable {
                    Divider()
                    settingToggle("Install updates automatically", "Wisp checks quietmachines.fyi once a day and installs a new version the next time it quits. Only your Wisp and macOS versions are sent.", value: $updates.automatic)
                }
            }
            if !systemNotice.isEmpty { Text(systemNotice).font(.system(size: 11)).foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 3) {
                Text("English · Apple silicon · On-device processing")
                Text("Accurate model: NVIDIA Parakeet TDT 0.6B v3 (CC BY 4.0), run with FluidAudio (Apache 2.0).")
            }.font(.system(size: 10)).foregroundStyle(.tertiary)
        }
    }
    func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { sectionLabel(title); VStack(spacing: 0, content: content).premiumCard(radius: 14) }
    }
    func settingDescription(_ title: String, _ detail: String) -> some View { VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 13, weight: .medium)); Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
    func settingToggle(_ title: String, _ detail: String, value: Binding<Bool>) -> some View { HStack { settingDescription(title, detail); Spacer(minLength: 18); Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small) }.padding(16) }
    func refreshPermissions() {
        microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized; accessibilityAllowed = Insertion.trusted
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            systemNotice = SMAppService.mainApp.status == .requiresApproval ? "Approve Wisp in System Settings → General → Login Items." : ""
        } catch { systemNotice = error.localizedDescription }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

func pageHeading(_ title: String, _ detail: String) -> some View { PageHeading(title: title, detail: detail) }

/// The house page title: 26 pt bold over a one-line description.
struct PageHeading: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 26, weight: .bold))
            Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
extension View {
    /// The dashboard's card: continuous corners, a hairline, and a soft shadow.
    /// The house card (Perch, Lumen): continuous corners, a faint fill and a hairline.
    func premiumCard(radius: CGFloat = 14) -> some View {
        background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.primary.opacity(0.075)))
    }
}

/// The two things Wisp does, each one click away.
struct HomeActions: View {
    @ObservedObject var model: Model
    @ObservedObject var notetaker: Notetaker
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            card(title: "Dictate", detail: "Hold Fn to talk and release to type. Use Fn + O to keep dictating between pauses.", symbol: "mic.fill",
                 colors: [Color(red: 0.55, green: 0.46, blue: 0.87), Color(red: 0.71, green: 0.56, blue: 0.93)]) {
                Keycap(label: Hotkeys.pushToTalkKey).colorScheme(.light)
                Spacer()
                Text(model.active ? "Listening…" : "Hold to talk").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            }
            card(title: "Wisp Notes", detail: "Talk freely in a meeting, or bring a recording. Review the summary, decisions and action items, then keep them in Notes.", symbol: "note.text",
                 colors: [Color(red: 0.16, green: 0.15, blue: 0.24), Color(red: 0.32, green: 0.27, blue: 0.47)]) {
                Spacer()
                if notetaker.state == .idle || isFailed {
                    Button("Import recording…") { model.chooseRecording() }
                        .buttonStyle(GhostButtonStyle(onDark: true)).help("Make notes from a voice memo or a meeting recording. You can also drop the file here.")
                }
                Button(notesLabel) { model.toggleNotes() }
                    .buttonStyle(PillButtonStyle(color: notetaker.isRecording ? .red : WispStyle.accent))
                    .disabled(notetaker.state == .writing || notetaker.state == .saving)
            }
            // Drop a voice memo or meeting recording on the card.
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { MeetingImport.accepts($0.lastPathComponent) }), notetaker.canImport() else { return false }
                model.importRecording(url); return true
            } isTargeted: { dropTargeted = $0 }
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(dropTargeted ? 0.7 : 0), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
        }
    }
    @ViewState private var dropTargeted = false
    private var isFailed: Bool { if case .failed = notetaker.state { return true }; return false }
    private var notesLabel: String {
        switch notetaker.state {
        case .recording, .starting: return "Stop notes"
        case .writing: return "Writing…"
        case .transcribing(_, let percent): return "Transcribing \(percent)%"
        case .review, .saving: return "Open draft"
        default: return "Start notes"
        }
    }
    private func card<Footer: View>(title: String, detail: String, symbol: String, colors: [Color], @ViewBuilder footer: () -> Footer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
            Text(detail).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.8)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            HStack(spacing: 8, content: footer)
        }
        .padding(18).frame(maxWidth: .infinity, minHeight: 186, alignment: .topLeading)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .shadow(color: colors[0].opacity(0.25), radius: 14, y: 6)
    }
}

/// Today at a glance; tapping it opens Analytics.
struct HomeStats: View {
    let usage: [DayUsage]
    let open: () -> Void
    var body: some View {
        let today = Usage.summary(usage, lastDays: 1), week = Usage.summary(usage, lastDays: 7)
        Button(action: open) {
            HStack(spacing: 0) {
                stat("Words today", "\(today.words)")
                Divider().frame(height: 34)
                stat("Saved this week", AnalyticsView.duration(week.secondsSaved))
                Divider().frame(height: 34)
                stat("Day streak", "\(Usage.streak(usage))")
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary).padding(.trailing, 16)
            }
            .padding(.vertical, 14).premiumCard().contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Open Analytics")
    }
    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).font(.system(size: 10.5)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 18)
    }
}

/// A card title in the house style: sentence case, 13 pt semibold, secondary.
func sectionLabel(_ text: String) -> some View { Text(text.prefix(1).uppercased() + text.dropFirst().lowercased()).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4) }
struct SoftButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11, weight: .medium)).foregroundStyle(prominent ? .white : WispStyle.accent)
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(prominent ? WispStyle.accent.opacity(configuration.isPressed ? 0.7 : 1) : WispStyle.accent.opacity(configuration.isPressed ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 7))
    }
}
struct QuietEmptyState: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 27, weight: .light)).foregroundStyle(WispStyle.accent.opacity(0.6)).frame(width: 66, height: 66).background(WispStyle.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 21))
            Text(title).font(.system(size: 15, weight: .medium))
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
        }.frame(maxWidth: .infinity).padding(.vertical, 65)
    }
}

struct LibraryView: View {
    @ObservedObject var model: Model
    let snippets: Bool
    @ViewState private var spoken = ""
    @ViewState private var written = ""
    @ViewState private var adding = false
    var entries: [Replacement] { snippets ? model.saved.snippets : model.saved.dictionary }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                pageHeading(snippets ? "Say less. Write more." : "A vocabulary that’s yours.", snippets ? "Turn a short phrase into the things you type often." : "Names, products, and words worth getting right.")
                Spacer(minLength: 12)
                Button { adding.toggle() } label: { Label(snippets ? "Add snippet" : "Add word", systemImage: "plus") }.buttonStyle(SoftButtonStyle(prominent: true))
            }
            if !snippets {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal").foregroundStyle(WispStyle.accent)
                    Text("Already knows \(TechVocabulary.terms.count) tech names and acronyms — GitHub, Kubernetes, Figma, Next.js, OAuth, CI/CD and more. Add your own names and terms here.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !snippets, let learned = model.recentlyLearned {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(WispStyle.accent)
                    Text("Learned “\(learned.written)” from your correction. Wisp now writes it when it hears “\(learned.spoken)”.")
                        .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button("Undo") { model.forget(learned) }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(WispStyle.accent)
                    Button { model.recentlyLearned = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }.buttonStyle(.plain).foregroundStyle(.secondary).help("Hide")
                }.padding(14).background(WispStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
            }
            if adding {
                VStack(alignment: .leading, spacing: 15) {
                    VStack(alignment: .leading, spacing: 6) { Text(snippets ? "When I say" : "When Wisp hears").font(.system(size: 11, weight: .medium)); TextField(snippets ? "insert my sign-off" : "wisp app", text: $spoken).textFieldStyle(.roundedBorder) }
                    VStack(alignment: .leading, spacing: 6) { Text(snippets ? "Insert this" : "Write this instead").font(.system(size: 11, weight: .medium)); TextField(snippets ? "Thanks,\nRohit" : "Wisp", text: $written, axis: .vertical).lineLimit(3...5).textFieldStyle(.roundedBorder) }
                    HStack {
                        Text(snippets ? "Triggers match your whole dictation." : "Only this exact phrase will be replaced.").font(.system(size: 10)).foregroundStyle(.secondary)
                        Spacer(); Button("Cancel") { adding = false }.buttonStyle(.plain).font(.system(size: 11))
                        Button("Save") { save() }.buttonStyle(SoftButtonStyle(prominent: true)).disabled(spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || written.isEmpty)
                    }
                }.padding(20).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 13))
            }
            if entries.isEmpty && !adding {
                QuietEmptyState(icon: snippets ? "text.quote" : "character.book.closed", title: snippets ? "Your everyday phrases, on cue." : "Make introductions once.", detail: snippets ? "Save a sign-off, link, or a full reply.\nThen speak its name to insert it." : "Add the names and terms you use.\nWisp will remember how you spell them.")
            }
            ForEach(entries) { item in
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Text(item.spoken).font(.system(size: 12, weight: .medium))
                            if item.learned == true { Text("Learned").font(.system(size: 9, weight: .medium)).foregroundStyle(WispStyle.accent).padding(.horizontal, 5).padding(.vertical, 1).background(WispStyle.accent.opacity(0.1), in: Capsule()).help("Added from a correction you typed") }
                        }
                        Text(item.written).font(.system(size: 12)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    Button { if snippets { model.saved.snippets.removeAll { $0.id == item.id } } else { model.saved.dictionary.removeAll { $0.id == item.id } }; model.persist() } label: { Image(systemName: "minus.circle").foregroundStyle(.tertiary) }.buttonStyle(.plain).help("Remove \(item.spoken)")
                }.padding(18).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 11))
            }
        }
    }
    func save() {
        let item = Replacement(spoken: spoken.trimmingCharacters(in: .whitespacesAndNewlines), written: written)
        if snippets { model.saved.snippets.append(item) } else { model.saved.dictionary.append(item) }
        model.persist(); spoken = ""; written = ""; adding = false
    }
}

/// The launcher and meeting-notes preferences. Its own view so it follows the notetaker's changes.
struct NotetakerSettings: View {
    @ObservedObject var notetaker: Notetaker
    @AppStorage(CallWatch.enabledKey) private var offerOnCalls = true
    @AppStorage(MeetingCalendar.enabledKey) private var useCalendar = false
    @ViewState private var calendarNote: String?
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Launcher at the bottom of the screen").font(.system(size: 12, weight: .medium))
                Text("Hover the small line to dictate or start the notetaker.").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 18)
            Toggle("Launcher", isOn: $notetaker.showLauncher).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(16)
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Record the other side").font(.system(size: 12, weight: .medium))
                Text("Includes other apps’ sound, like your meeting app, labeled “Others”. macOS asks once.").font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            Toggle("Record the other side", isOn: $notetaker.recordOthers).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(16)
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Attach the recording").font(.system(size: 12, weight: .medium))
                Text("Adds the meeting audio to the note, so you can check what was said. Kept on this Mac until you save or discard.").font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            Toggle("Attach the recording", isOn: $notetaker.keepRecording).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(16)
        Divider()
        VoiceModelRow()
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Notes style").font(.system(size: 12, weight: .medium))
                Text("What the notes focus on. Pick one for the kind of meeting you have most.").font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            Picker("Notes style", selection: $notetaker.template) { ForEach(NoteTemplate.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden().fixedSize().controlSize(.small)
        }.padding(16)
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Offer notes when a call starts").font(.system(size: 12, weight: .medium))
                Text("When Zoom, Teams, FaceTime or Slack starts using the microphone, or a Google Meet, Teams or Zoom page in your browser does, Wisp asks whether to take notes.").font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            Toggle("Offer notes when a call starts", isOn: $offerOnCalls).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(16)
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Name notes from your calendar").font(.system(size: 12, weight: .medium))
                Text(calendarNote ?? "Uses the event happening now for the note’s title, and who was invited to spell names. Read on this Mac; macOS asks once.")
                    .font(.system(size: 10)).foregroundStyle(calendarNote == nil ? Color.secondary : Color.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            Toggle("Name notes from your calendar", isOn: Binding(get: { useCalendar && MeetingCalendar.authorized }, set: { on in
                guard on else { useCalendar = false; calendarNote = nil; return }
                Task { @MainActor in
                    let allowed = await MeetingCalendar.requestAccess()
                    useCalendar = allowed
                    calendarNote = allowed ? nil : "Calendar access is off. Turn on Wisp in System Settings → Privacy & Security → Calendars."
                }
            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(16)
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Save notes to").font(.system(size: 12, weight: .medium))
                Text(notetaker.destination == .wisp
                     ? "When a meeting ends, review the notes in the widget, then save. They’re kept in Wisp’s Notes tab with the recording, so Apple Notes doesn’t fill up."
                     : "When a meeting ends, review the notes in the widget, then save. Each note goes to Apple Notes with the recording attached.")
                    .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 18)
            Picker("Save notes to", selection: $notetaker.destination) { ForEach(NotesDestination.allCases, id: \.self) { Text($0.name).tag($0) } }
                .labelsHidden().pickerStyle(.segmented).fixedSize().controlSize(.small)
        }.padding(16)
        // Only asked when notes go to Apple Notes. *Send to Apple Notes* on a saved note uses the same folder (default "Wisp").
        if notetaker.destination == .appleNotes {
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Apple Notes folder").font(.system(size: 12, weight: .medium))
                    Text("The folder in Apple Notes that saved notes go to.")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 18)
                TextField("Wisp", text: $notetaker.folder).textFieldStyle(.roundedBorder).frame(width: 150)
            }.padding(16)
        }
    }
}

struct Keycap: View {
    let label: String
    var body: some View {
        Text(label).font(.system(size: 11, weight: .medium, design: .rounded))
            .frame(minWidth: label.count > 2 ? 40 : 20, minHeight: 20).padding(.horizontal, label.count > 2 ? 4 : 0)
            .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(WispStyle.line, lineWidth: 1))
    }
}

/// Up to two languages as removable chips, plus a menu of everything Apple transcribes on this Mac.
struct LanguagePicker: View {
    @ObservedObject var model: Model
    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.languages, id: \.self) { id in
                HStack(spacing: 5) {
                    Text(Model.shortLanguageName(id, among: model.languages)).font(.system(size: 11)).lineLimit(1)
                    if model.languages.count > 1 {
                        Button { model.toggleLanguage(id) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove \(Model.languageName(id))")
                    }
                }
                .padding(.horizontal, 9).frame(height: 24)
                .background(WispStyle.accent.opacity(0.1), in: Capsule())
            }
            Menu {
                ForEach(model.availableLanguages, id: \.self) { id in
                    Toggle(Model.languageName(id), isOn: Binding(get: { model.languages.contains(id) }, set: { _ in model.toggleLanguage(id) }))
                }
            } label: {
                Image(systemName: model.languages.count < 2 ? "plus" : "arrow.left.arrow.right").font(.system(size: 10, weight: .medium))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(model.languages.count < 2 ? "Add a language" : "Change languages")
            .disabled(model.availableLanguages.isEmpty)
        }
    }
}
