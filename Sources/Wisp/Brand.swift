import AppKit

/// Wisp's mark (a white waveform on a lavender tile) and its app icon.
/// Drawn in code so the app icon and the sidebar logo are the same drawing; the menu bar uses the matching SF Symbol.
/// `scripts/make-icon.sh` compiles this file to render `Resources/AppIcon.icns`.
/// Geometry is in a 1024-point icon canvas, y up. The waveform is our own drawing: SF Symbols can't be used in app icons.
enum Brand {
    static let canvas: CGFloat = 1024
    /// macOS icon grid: an 824-point rounded square centered on the canvas, leaving room for the drop shadow.
    static let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    static let tileRadius: CGFloat = 185

    /// The rhythm of the SF Symbol `waveform` shown in the menu bar, so the icon and menu bar read as one mark.
    private static let heights: [CGFloat] = [0.22, 0.62, 1, 0.50, 0.79, 0.30]
    private static let barWidth: CGFloat = 40, barGap: CGFloat = 44, tallest: CGFloat = 440

    /// Six thin rounded bars, a voice caught mid-word.
    static var bars: CGPath {
        let total = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * barGap
        let path = CGMutablePath()
        for (i, h) in heights.enumerated() {
            let x = canvas / 2 - total / 2 + CGFloat(i) * (barWidth + barGap), height = max(tallest * h, barWidth)
            path.addRoundedRect(in: CGRect(x: x, y: canvas / 2 - height / 2, width: barWidth, height: height), cornerWidth: barWidth / 2, cornerHeight: barWidth / 2)
        }
        return path
    }

    // MARK: Drawing

    /// The full icon canvas: drop shadow plus tile.
    static func drawIcon(_ ctx: CGContext) {
        let k = deviceScale(ctx)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 28 * k, color: rgb(0.10, 0.05, 0.25, 0.30))
        ctx.addPath(tilePath); ctx.setFillColor(rgb(0.55, 0.46, 0.87)); ctx.fillPath()
        ctx.restoreGState()
        drawTile(ctx)
    }

    /// The tile alone, in canvas coordinates (`tile`). Scale the context to draw it elsewhere.
    static func drawTile(_ ctx: CGContext) {
        let k = deviceScale(ctx)
        ctx.saveGState()
        ctx.addPath(tilePath); ctx.clip()
        // Wisp's accent (`WispStyle.accent`) at the top left, opening up to luminous lavender at the bottom right.
        ctx.drawLinearGradient(gradient([(0, rgb(0.45, 0.35, 0.85)), (0.5, rgb(0.58, 0.48, 0.92)), (1, rgb(0.77, 0.70, 0.98))]),
                               start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // Depth: a deeper violet pooled in the lower left, light from above, and a soft halo behind the voice.
        radial(ctx, CGPoint(x: 90, y: 90), 820, rgb(0.28, 0.17, 0.66, 0.34))
        radial(ctx, CGPoint(x: 430, y: 1000), 680, rgb(1, 1, 1, 0.20))
        radial(ctx, CGPoint(x: 512, y: 512), 340, rgb(1, 1, 1, 0.20))

        // White waveform: a tight contact shadow to lift it off the tile, a faint glow, then a pearl finish.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8 * k), blur: 16 * k, color: rgb(0.18, 0.08, 0.45, 0.32))
        ctx.addPath(bars); ctx.setFillColor(rgb(1, 1, 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 40 * k, color: rgb(1, 1, 1, 0.55))
        ctx.addPath(bars); ctx.setFillColor(rgb(1, 1, 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(bars); ctx.clip()
        ctx.drawLinearGradient(gradient([(0, rgb(0.92, 0.89, 1)), (0.55, rgb(1, 1, 1)), (1, rgb(1, 1, 1))]),
                               start: CGPoint(x: 512, y: 292), end: CGPoint(x: 512, y: 732), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()

        // Bevel: a bright inner edge at the top, a slightly darker one at the bottom, like Apple's glass icons.
        ctx.addPath(tilePath); ctx.setLineWidth(8); ctx.replacePathWithStrokedPath(); ctx.clip()
        ctx.drawLinearGradient(gradient([(0, rgb(0.20, 0.10, 0.50, 0.30)), (0.45, rgb(1, 1, 1, 0)), (1, rgb(1, 1, 1, 0.60))]),
                               start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
        ctx.restoreGState()
    }

    /// The tile at any size, for in-app logos. Renders at the display's scale.
    static func logo(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: rect.width / tile.width, y: rect.height / tile.height)
            ctx.translateBy(x: -tile.minX, y: -tile.minY)
            drawTile(ctx)
            return true
        }
    }

    // MARK: Helpers

    static var tilePath: CGPath { CGPath(roundedRect: tile, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil) }

    /// Shadows ignore the CTM, so blur sizes are scaled by hand to look the same at every size.
    private static func deviceScale(_ ctx: CGContext) -> CGFloat {
        let t = ctx.userSpaceToDeviceSpaceTransform
        return hypot(t.a, t.b)
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    private static func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
    }
    private static func radial(_ ctx: CGContext, _ center: CGPoint, _ radius: CGFloat, _ color: CGColor) {
        ctx.drawRadialGradient(gradient([(0, color), (1, color.copy(alpha: 0)!)]), startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
}
