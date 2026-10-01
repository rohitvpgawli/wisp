import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement
import WispCore

enum WispStyle {
    static let accent = Color(red: 0.55, green: 0.46, blue: 0.87)
    static let line = Color.primary.opacity(0.07)
    static let surface = Color(nsColor: .controlBackgroundColor)
}

struct MainView: View {
    @ObservedObject var model: Model
    @ViewState private var selection = "Home"
    @ViewState private var demo: Model.Phase = .listening
    @ViewState private var microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    @ViewState private var accessibilityAllowed = Insertion.trusted
    @ViewState private var query = ""
    @ViewState private var confirmClear = false
    @ViewState private var copiedEntry: UUID?
    @ViewState private var systemNotice = ""
    @AppStorage(DiagnosticsRecorder.defaultsKey) private var saveDiagnostics = false
    @ViewState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    private let tabs = [("Home", "square.grid.2x2"), ("Analytics", "chart.bar.xaxis"), ("History", "clock.arrow.circlepath"), ("Dictionary", "character.book.closed"), ("Snippets", "text.quote"), ("Settings", "slider.horizontal.3")]
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(WispStyle.line).frame(width: 1)
            VStack(spacing: 0) {
                HStack {
                    Text(selection).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 5) { Circle().fill(Color.green.opacity(0.8)).frame(width: 5, height: 5); Text("On-device dictation").font(.system(size: 11)) }.foregroundStyle(.secondary)
                }.padding(.horizontal, 32).frame(height: 48)
                Divider().opacity(0.4)
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        switch selection {
                        case "Analytics": AnalyticsView(model: model)
                        case "History": history
                        case "Dictionary": LibraryView(model: model, snippets: false)
                        case "Snippets": LibraryView(model: model, snippets: true)
                        case "Settings": settings
                        default: home
                        }
                    }.padding(32).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
                }
            }.background(Color(nsColor: .windowBackgroundColor))
        }.tint(WispStyle.accent)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshPermissions() }
            .onReceive(model.$requestedTab.compactMap { $0 }) { tab in selection = tab; model.requestedTab = nil }
            .confirmationDialog("Delete all saved dictations?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete history", role: .destructive) { model.saved.history = []; model.persist() }
            } message: { Text("Your dictionary and snippets will stay. This cannot be undone.") }
    }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(LinearGradient(colors: [WispStyle.accent, WispStyle.accent.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 10))
                Text("Wisp").font(.system(size: 21, weight: .semibold, design: .rounded))
            }.padding(.horizontal, 12).padding(.top, 22).padding(.bottom, 34)
            Text("WORKSPACE").font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(.tertiary).padding(.horizontal, 14).padding(.bottom, 10)
            ForEach(tabs, id: \.0) { title, icon in
                Button { selection = title } label: {
                    HStack(spacing: 11) {
                        Image(systemName: icon).font(.system(size: 14)).frame(width: 18)
                        Text(title).font(.system(size: 13, weight: selection == title ? .medium : .regular)).lineLimit(1).fixedSize()
                        Spacer()
                        if title == "History" && !model.saved.history.isEmpty { Text("\(model.saved.history.count)").font(.system(size: 10)).foregroundStyle(.tertiary) }
                        if title == "Dictionary", let count = model.saved.suggestions?.count, count > 0 {
                            Text("\(count)").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).frame(height: 16).background(WispStyle.accent, in: Capsule())
                                .accessibilityLabel("\(count) suggestions")
                        }
                    }.foregroundStyle(selection == title ? WispStyle.accent : Color.secondary)
                        .padding(.horizontal, 12).frame(height: 38)
                        .background(selection == title ? WispStyle.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.bottom, 4)
            }
            Spacer(minLength: 30)
            Divider().padding(.horizontal, 10)
            HStack(spacing: 8) {
                Image(systemName: "lock.shield").font(.system(size: 13))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Just you and your Mac").font(.system(size: 10, weight: .medium))
                    Text("Wisp \(version)").font(.system(size: 10)).foregroundStyle(.tertiary)
                }
            }.foregroundStyle(.secondary).padding(12).padding(.vertical, 10)
        }.padding(.horizontal, 14).frame(width: 190).background(.ultraThinMaterial)
    }
    var home: some View {
        VStack(alignment: .leading, spacing: 24) {
            pageHeading("A quieter way to write.", "Speak naturally. Stay in the app you’re using.")
            notchPreview
            HStack(alignment: .top, spacing: 22) {
                shortcut("Press to dictate", detail: "Speak, then pause. Wisp types it for you.", keys: model.shortcut.symbols)
                Rectangle().fill(WispStyle.line).frame(width: 1, height: 64)
                shortcut("Or hold to talk", detail: "Hold the same keys. Release to insert.", keys: model.shortcut.symbols)
            }.padding(.vertical, 3)
            if !microphoneAllowed || !accessibilityAllowed {
                VStack(alignment: .leading, spacing: 13) {
                    sectionLabel("MAKE YOURSELF AT HOME")
                    VStack(spacing: 0) {
                        permissionRow("Microphone", detail: "Listen only when you start dictation.", icon: "mic", allowed: microphoneAllowed) {
                            Task { microphoneAllowed = await AVCaptureDevice.requestAccess(for: .audio) }
                        }
                        Divider().padding(.leading, 52)
                        permissionRow("Type into your apps", detail: "Place your words at the cursor.", icon: "cursorarrow.rays", allowed: accessibilityAllowed) { Insertion.requestPermission() }
                    }.background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 13)).overlay(RoundedRectangle(cornerRadius: 13).stroke(WispStyle.line, lineWidth: 1))
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 4) { Text("You’re ready to go").font(.system(size: 13, weight: .medium)); Text("Click any text field, then hold your shortcut.").font(.system(size: 11)).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Try dictation") { model.toggle() }.buttonStyle(SoftButtonStyle())
                }.padding(16).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
            }
            if model.active && !model.isPreview {
                HStack { Label(model.phase.rawValue, systemImage: "waveform"); Spacer(); Button("Finish") { model.finish() }; Button("Cancel") { model.cancel() } }.font(.system(size: 12))
            }
        }
    }
    var notchPreview: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.85, green: 0.79, blue: 0.85), Color(red: 0.94, green: 0.84, blue: 0.79), Color(red: 0.82, green: 0.83, blue: 0.93)], startPoint: .topLeading, endPoint: .bottomTrailing)
                // The same header used by the real panel, with no microphone access.
                VStack(spacing: 0) {
                    NotchHeader(phase: demo, level: demo == .listening ? 0.72 : 0, startedAt: Date(), preview: true, cameraWidth: 150, height: 36, shortcut: model.shortcut.display)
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
        }.clipShape(RoundedRectangle(cornerRadius: 15)).overlay(RoundedRectangle(cornerRadius: 15).stroke(WispStyle.line, lineWidth: 1))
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
                Divider()
                HStack(alignment: .top) {
                    settingDescription("Languages", model.languages.count > 1 ? "Wisp picks the right one for each sentence." : "Add a second language and Wisp detects which you're speaking.")
                    Spacer()
                    LanguagePicker(model: model)
                }.padding(16)
                Divider()
                HStack {
                    settingDescription("Shortcut", "Press to dictate, or hold to talk.")
                    Spacer()
                    ShortcutRecorder(model: model)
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
                settingToggle("Smart cleanup", model.smartCleanupAvailable ? "Removes fillers and false starts, keeps your self-corrections, and fixes punctuation with Apple’s on-device AI. Nothing leaves your Mac." : "Removes um and uh and formats times and amounts. Turn on Apple Intelligence for AI cleanup.", value: $model.cleanup)
                Divider()
                settingToggle("Spoken punctuation", "Say “comma” or “new paragraph” to format text.", value: $model.commands)
            }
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
                HStack { settingDescription("Accessibility", "Allow Wisp to insert into other apps."); Spacer(); Button(accessibilityAllowed ? "Enabled" : "Enable") { Insertion.requestPermission() }.buttonStyle(SoftButtonStyle()).disabled(accessibilityAllowed) }.padding(16)
                Divider()
                settingToggle("Launch at login", "Ready whenever you open your Mac.", value: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
            }
            if !systemNotice.isEmpty { Text(systemNotice).font(.system(size: 11)).foregroundStyle(.secondary) }
            Text("English · Apple silicon · On-device processing").font(.system(size: 10)).foregroundStyle(.tertiary)
        }
    }
    func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { sectionLabel(title); VStack(spacing: 0, content: content).background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(WispStyle.line, lineWidth: 1)) }
    }
    func settingDescription(_ title: String, _ detail: String) -> some View { VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 12, weight: .medium)); Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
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

func pageHeading(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 8) { Text(title).font(.system(size: 25, weight: .semibold)).tracking(-0.6); Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
}
func sectionLabel(_ text: String) -> some View { Text(text).font(.system(size: 9, weight: .semibold)).tracking(1.3).foregroundStyle(.tertiary) }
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
            if !snippets, let suggestions = model.saved.suggestions, !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("FROM YOUR EDITS")
                    VStack(spacing: 0) {
                        ForEach(suggestions) { item in
                            HStack(spacing: 10) {
                                Text(item.spoken).font(.system(size: 12)).foregroundStyle(.secondary).strikethrough(color: .secondary.opacity(0.6))
                                Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                                Text(item.written).font(.system(size: 12, weight: .medium))
                                Spacer()
                                Button("Dismiss") { model.dismissSuggestion(item) }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                                Button("Add") { model.acceptSuggestion(item) }.buttonStyle(SoftButtonStyle(prominent: true))
                            }
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            if item.id != suggestions.last?.id { Divider().padding(.leading, 16) }
                        }
                    }
                    .background(WispStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(WispStyle.accent.opacity(0.25), lineWidth: 1))
                    Text("You corrected these after Wisp typed them. Add one and Wisp will hear and spell it your way. Wisp re-reads only the text it just typed, once, and learns nothing until you add it.")
                        .font(.system(size: 10)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
                }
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
            if entries.isEmpty && !adding && (snippets || (model.saved.suggestions ?? []).isEmpty) {
                QuietEmptyState(icon: snippets ? "text.quote" : "character.book.closed", title: snippets ? "Your everyday phrases, on cue." : "Make introductions once.", detail: snippets ? "Save a sign-off, link, or a full reply.\nThen speak its name to insert it." : "Add the names and terms you use.\nWisp will remember how you spell them.")
            }
            ForEach(entries) { item in
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) { Text(item.spoken).font(.system(size: 12, weight: .medium)); Text(item.written).font(.system(size: 12)).foregroundStyle(.secondary).textSelection(.enabled) }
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

/// Click, then press the new combination. Esc cancels.
struct ShortcutRecorder: View {
    @ObservedObject var model: Model
    @ViewState private var recording = false
    @ViewState private var problem = ""
    @ViewState private var monitor: Any?
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 8) {
                Button(action: { recording ? stop() : start() }) {
                    HStack(spacing: 3) {
                        if recording { Text("Type shortcut…").font(.system(size: 11)).foregroundStyle(WispStyle.accent).padding(.horizontal, 6) }
                        else { ForEach(model.shortcut.symbols, id: \.self) { Keycap(label: $0) } }
                    }.frame(minWidth: 110, minHeight: 28)
                        .background(recording ? WispStyle.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(recording ? WispStyle.accent : WispStyle.line, lineWidth: 1))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help(recording ? "Press Esc to cancel" : "Click to record a new shortcut")
                    .accessibilityLabel(recording ? "Recording shortcut. Press Esc to cancel." : "Shortcut \(model.shortcut.display). Click to change.")
                if model.shortcut != .standard && !recording {
                    Button { problem = model.setShortcut(.standard) ?? "" } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Reset to \(Shortcut.standard.display)")
                }
            }
            if !problem.isEmpty { Text(problem).font(.system(size: 10)).foregroundStyle(.orange).multilineTextAlignment(.trailing).frame(maxWidth: 240, alignment: .trailing) }
        }
        .onDisappear { if recording { stop() } }
    }
    func start() {
        problem = ""; recording = true
        // Release the current shortcut so pressing it again can be recorded.
        model.suspendShortcut?()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 && event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .function, .numericPad]).isEmpty {
                stop(); return nil
            }
            problem = model.setShortcut(Shortcut(event: event)) ?? ""
            finishRecording()
            return nil
        }
    }
    func stop() {
        _ = model.registerShortcut?(model.shortcut)
        finishRecording()
    }
    private func finishRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; recording = false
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
