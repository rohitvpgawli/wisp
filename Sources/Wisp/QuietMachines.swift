import AppKit
import SwiftUI

// Shared by Lumen, Wisp and Perch: keep the three copies of this file identical.
// The Support page and the "F*ck Subscriptions" page, drawn the same way in every Quiet Machines app.
// Self-contained (no @State) so it builds in each app's package as is; colours adapt to light and dark.

enum QuietMachines {
    static let studio = "Quiet Machines"
    static let company = "One Trinity Consulting Inc."
    static let city = "Vancouver"
    static let supportEmail = "support@trillium.one"
    static let website = URL(string: "https://quietmachines.fyi")!

    struct Product: Identifiable {
        let id: String
        let name: String
        let tagline: String
        let url: URL
        let bundleID: String
        let symbol: String
        let tint: Color
    }

    static let products = [
        Product(id: "lumen", name: "Lumen", tagline: "A teleprompter that hangs from the notch and only scrolls while you talk.",
                url: URL(string: "https://quietmachines.fyi/lumen")!, bundleID: "com.lumen.teleprompter",
                symbol: "text.aligncenter", tint: Color(red: 0.941, green: 0.875, blue: 0.784)),
        Product(id: "wisp", name: "Wisp", tagline: "Private dictation and meeting notes. Talk naturally; clean text appears in any app.",
                url: URL(string: "https://quietmachines.fyi/wisp")!, bundleID: "studio.wisp.mac",
                symbol: "waveform", tint: Color(red: 0.55, green: 0.46, blue: 0.87)),
        Product(id: "perch", name: "Perch", tagline: "Your coding agents at the edge of your Mac. Approve, answer and reply in a keystroke.",
                url: URL(string: "https://quietmachines.fyi/perch/")!, bundleID: "studio.perch.mac",
                symbol: "bird", tint: Color(red: 1.0, green: 0.72, blue: 0.30))
    ]

    /// The running app's name and version, for the support email and the page copy.
    static var appName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ProcessInfo.processInfo.processName }
    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    /// Opens a new email to support with the app, version and macOS filled in, so nobody has to look them up.
    static func emailSupport() {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "\(appName) \(appVersion): "),
            URLQueryItem(name: "body", value: "\n\n\n—\n\(appName) \(appVersion) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
        ]
        if let url = components.url { NSWorkspace.shared.open(url) }
    }

    static func copySupportAddress() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(supportEmail, forType: .string)
    }

    /// The app if it is on this Mac, so "More from Quiet Machines" can open it instead of its web page.
    static func installedURL(_ product: Product) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: product.bundleID)
    }

    static func open(_ product: Product) {
        if let app = installedURL(product) {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(product.url)
        }
    }
}

// MARK: - Support

struct QMSupportPage: View {
    /// The app's accent, and the ink that reads on it.
    let accent: Color
    let accentInk: Color

    private var others: [QuietMachines.Product] {
        QuietMachines.products.filter { $0.bundleID != Bundle.main.bundleIdentifier && $0.name != QuietMachines.appName }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            QMGroup("Get help", footer: "A person reads every email, usually within one business day.") {
                QMRow("Email support", detail: QuietMachines.supportEmail, symbol: "envelope", tint: accent) {
                    HStack(spacing: 8) {
                        Button("Copy address", action: QuietMachines.copySupportAddress)
                            .buttonStyle(QMButtonStyle())
                        Button("Email us", action: QuietMachines.emailSupport)
                            .buttonStyle(QMButtonStyle(fill: accent, ink: accentInk))
                    }
                }
            }
            QMGroup("Who makes \(QuietMachines.appName)") {
                QMRow(QuietMachines.studio,
                      detail: "A small design studio in \(QuietMachines.city) making Mac apps you pay for once and keep.",
                      symbol: "building.2", tint: accent) {
                    Button("quietmachines.fyi") { NSWorkspace.shared.open(QuietMachines.website) }
                        .buttonStyle(QMButtonStyle(trailingSymbol: "arrow.up.right"))
                }
                QMDivider()
                QMRow(QuietMachines.company, detail: "The company that sells and supports Quiet Machines apps.",
                      symbol: "checkmark.seal", tint: accent) { EmptyView() }
                QMDivider()
                QMRow("Version", detail: "\(QuietMachines.appName) \(QuietMachines.appVersion)", symbol: "info.circle", tint: accent) { EmptyView() }
            }
            QMGroup("More from Quiet Machines", footer: "Every one is a one-time purchase. No account, no server, no renewal email.") {
                ForEach(Array(others.enumerated()), id: \.element.id) { index, product in
                    if index > 0 { QMDivider() }
                    QMProductRow(product: product)
                }
            }
        }
    }
}

private struct QMProductRow: View {
    let product: QuietMachines.Product

    var body: some View {
        let installed = QuietMachines.installedURL(product)
        QMRow(product.name, detail: product.tagline, icon: {
            if let installed {
                Image(nsImage: NSWorkspace.shared.icon(forFile: installed.path))
                    .resizable().interpolation(.high).frame(width: 34, height: 34)
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(product.tint.opacity(0.16))
                    .overlay(Image(systemName: product.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(product.tint))
                    .frame(width: 34, height: 34)
            }
        }) {
            Button(installed == nil ? "Learn more" : "Open") { QuietMachines.open(product) }
                .buttonStyle(QMButtonStyle(trailingSymbol: installed == nil ? "arrow.up.right" : nil))
        }
    }
}

// MARK: - F*ck Subscriptions

struct QMNoSubscriptionsPage: View {
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Your apps. Not your landlord.")
                    .font(.system(size: 30, weight: .heavy)).tracking(-0.7)
                Text("Most apps want rent. We build a few you pay for once and keep: \(QuietMachines.appName) is one of them.")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [accent.opacity(0.22), accent.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(accent.opacity(0.28)))

            QMGroup("Our whole point") {
                QMRow("Pay once.", detail: "Keep it for good. No monthly bill, no price that creeps up.", symbol: "checkmark.circle", tint: accent) { EmptyView() }
                QMDivider()
                QMRow("No account.", detail: "No server, no sign-in, no renewal email.", symbol: "person.crop.circle.badge.xmark", tint: accent) { EmptyView() }
                QMDivider()
                QMRow("Runs on your Mac.", detail: "Your stuff stays there. Nothing to sync, nothing to lose when a company changes its mind.",
                      symbol: "lock.laptopcomputer", tint: accent) { EmptyView() }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("“Good software should feel like a purchase, not a relationship you have to end.”")
                    .font(.system(size: 16, weight: .medium)).italic()
                    .fixedSize(horizontal: false, vertical: true)
                Text("Sometimes a subscription is the right answer. When it isn’t, there’s usually a way out: free and one-time alternatives to the tools that rent themselves to you.")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Find your way out") { NSWorkspace.shared.open(QuietMachines.website) }
                    .buttonStyle(QMButtonStyle(trailingSymbol: "arrow.up.right"))
                    .padding(.top, 4)
            }
            .padding(.horizontal, 4)
        }
    }
}

// MARK: - Sidebar footer

/// The bottom of every sidebar: "F*ck Subscriptions" over the app version, opening the page above.
struct QMSidebarFooter: View {
    let selected: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1).padding(.horizontal, 18)
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: "hand.raised").font(.system(size: 14, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? accent : Color.secondary).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "F*ck Subscriptions").font(.system(size: 12, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? accent : Color.primary)
                        Text("Version \(QuietMachines.appVersion)").font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? accent.opacity(0.13) : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

// MARK: - House pieces (the same shapes the app windows use)

struct QMGroup<Content: View>: View {
    let title: String?
    let footer: String?
    let content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4) }
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.035)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.075)))
            if let footer {
                Text(footer).font(.system(size: 11.5)).foregroundStyle(.tertiary)
                    .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct QMDivider: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1).padding(.leading, 16) }
}

struct QMRow<Icon: View, Trailing: View>: View {
    let title: String
    let detail: String?
    let icon: Icon
    let trailing: Trailing

    init(_ title: String, detail: String? = nil, @ViewBuilder icon: () -> Icon, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.icon = icon()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 14) {
            icon
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .lineSpacing(1.5).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            Spacer(minLength: 16)
            trailing
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(minHeight: 52)
    }
}

extension QMRow where Icon == QMSymbolTile {
    init(_ title: String, detail: String? = nil, symbol: String, tint: Color, @ViewBuilder trailing: () -> Trailing) {
        self.init(title, detail: detail, icon: { QMSymbolTile(symbol: symbol, tint: tint) }, trailing: trailing)
    }
}

struct QMSymbolTile: View {
    let symbol: String
    let tint: Color
    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.14))
            .overlay(Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint))
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
    }
}

/// The house button: a small rounded rectangle, filled with the accent when given one.
struct QMButtonStyle: ButtonStyle {
    var fill: Color? = nil
    var ink: Color? = nil
    var trailingSymbol: String? = nil

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        HStack(spacing: 5) {
            configuration.label
            if let trailingSymbol { Image(systemName: trailingSymbol).font(.system(size: 10, weight: .bold)) }
        }
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(ink ?? Color.primary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background {
            if let fill { shape.fill(fill) } else { shape.fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.08)) }
        }
        .overlay { if fill == nil { shape.strokeBorder(Color.primary.opacity(0.08)) } }
        .opacity(configuration.isPressed && fill != nil ? 0.85 : 1)
        .contentShape(shape)
        .fixedSize()
    }
}

/// One window size for every Quiet Machines app.
enum House {
    static let defaultSize = CGSize(width: 1080, height: 720)
    static let minSize = CGSize(width: 900, height: 620)
    static let sidebarWidth: CGFloat = 224
    /// Clears the traffic lights; the logo row and the page title share this top edge.
    static let topInset: CGFloat = 46
    /// Pages stop growing here so rows stay readable on wide windows.
    static let contentMaxWidth: CGFloat = 820
}
