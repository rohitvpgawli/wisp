import SwiftUI
import AppKit
import WispCore

/// Settings rows for per-app sentence styles: one row for each app with a non-standard style, plus an "Add app" menu.
struct AppStylesSettings: View {
    @ObservedObject var model: Model

    /// Apps with an override, and running apps whose default style isn't Standard, sorted by name.
    private var shown: [String] {
        var ids = Set(model.appStyles.keys)
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, AppStyles.defaultStyle(forBundleID: id) != .standard { ids.insert(id) }
        }
        return ids.sorted { displayName($0).localizedCaseInsensitiveCompare(displayName($1)) == .orderedAscending }
    }

    /// Running apps that could be added: not Wisp, not already shown.
    private var candidates: [(id: String, name: String)] {
        let own = Bundle.main.bundleIdentifier
        let listed = Set(shown)
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { app -> (id: String, name: String)? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != own, !listed.contains(id), seen.insert(id).inserted else { return nil }
            return (id, app.localizedName ?? id)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("App styles").font(.system(size: 12, weight: .medium))
                    Text("How sentences end in each app. Chat apps start Casual, terminals start Code.")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Menu {
                    ForEach(candidates, id: \.id) { app in
                        Button(app.name) { add(app.id) }
                    }
                } label: {
                    Text("Add app").font(.system(size: 11)).foregroundStyle(WispStyle.accent)
                }
                .menuStyle(.borderlessButton).buttonStyle(.plain).fixedSize()
                .disabled(candidates.isEmpty)
            }
            .padding(16)
            ForEach(shown, id: \.self) { id in
                Divider()
                row(id)
            }
        }
    }

    private func row(_ id: String) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: icon(id)).resizable().frame(width: 16, height: 16)
            Text(displayName(id)).font(.system(size: 12)).lineLimit(1)
            Spacer()
            Picker("Style", selection: Binding(get: { model.style(for: id) }, set: { model.appStyles[id] = $0 })) {
                ForEach(AppStyle.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .labelsHidden().fixedSize().controlSize(.small)
            if model.appStyles[id] != nil {
                Button { model.appStyles[id] = nil } label: {
                    Image(systemName: "minus.circle").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain).help("Use the app's default style")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    /// Starts the app in Casual, or in its default style when that isn't Standard.
    private func add(_ id: String) {
        let style = AppStyles.defaultStyle(forBundleID: id)
        model.appStyles[id] = style == .standard ? .casual : style
    }

    private func url(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    private func icon(_ id: String) -> NSImage {
        guard let url = url(id) else { return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage() }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// The app's name as Finder shows it, or its bundle ID when the app can't be found.
    private func displayName(_ id: String) -> String {
        guard let url = url(id) else { return id }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
