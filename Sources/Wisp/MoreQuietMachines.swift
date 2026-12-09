import AppKit
import SwiftUI

/// The "Quiet Machines" tab: Wisp's sister apps, and a way to pass Wisp on. It only appears when you open
/// the tab: no banners, badges or prompts elsewhere in Wisp (held for later, Dec 2026).
enum ShareWisp {
    static let url = URL(string: "https://quietmachines.fyi/wisp")!
    static let message = "Wisp: free, private dictation and meeting notes for Mac. Everything stays on your Mac."

    static func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }

    /// The system share sheet (Messages, Mail, AirDrop…), anchored to a view such as the menu bar icon.
    @MainActor static func showPicker(relativeTo view: NSView) {
        NSSharingServicePicker(items: [message, url]).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}

struct MoreQuietMachinesPage: View {
    /// One-time prices, mirrored from the studio site (lib/products.ts). Real prices only: no "was" price.
    static let prices = ["perch": "$29 once", "lumen": "$19 once"]
    @ViewState private var copied = false

    private var apps: [QuietMachines.Product] { QuietMachines.products.filter { $0.id != "wisp" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(apps) { AppCard(product: $0, price: Self.prices[$0.id] ?? "") }
            }
            QMGroup("Share Wisp", footer: "Wisp is free and open source. Telling a friend is the best way to keep it that way.") {
                QMRow("Send Wisp to someone", detail: ShareWisp.url.absoluteString.replacingOccurrences(of: "https://", with: ""), symbol: "square.and.arrow.up", tint: WispStyle.accent) {
                    HStack(spacing: 8) {
                        Button(copied ? "Copied" : "Copy link") {
                            ShareWisp.copyLink()
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                        }
                        .buttonStyle(QMButtonStyle())
                        ShareLink(item: ShareWisp.url, message: Text(ShareWisp.message)) { Text("Share…") }
                            .buttonStyle(QMButtonStyle(fill: WispStyle.accent, ink: .white))
                    }
                }
            }
        }
    }
}

private struct AppCard: View {
    let product: QuietMachines.Product
    let price: String

    var body: some View {
        let installed = QuietMachines.installedURL(product)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Group {
                    if let installed {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: installed.path)).resizable().interpolation(.high)
                    } else {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(product.tint.opacity(0.18))
                            .overlay(Image(systemName: product.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(product.tint))
                    }
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(product.name).font(.system(size: 17, weight: .bold))
                    Text(installed == nil ? price + " · yours for life" : "Installed").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Text(product.tagline).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(installed == nil ? "See \(product.name)" : "Open \(product.name)") { QuietMachines.open(product) }
                .buttonStyle(QMButtonStyle(trailingSymbol: installed == nil ? "arrow.up.right" : nil))
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(product.tint.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(product.tint.opacity(0.22)))
    }
}
