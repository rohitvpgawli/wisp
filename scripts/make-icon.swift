// Renders Wisp's app icon (drawn by Sources/Wisp/Brand.swift) into an .iconset.
// Usage: ./scripts/make-icon.sh   (no Xcode needed)
import AppKit

@main enum MakeIcon {
    static func png(_ pixels: Int) -> Data {
        let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: CGFloat(pixels) / Brand.canvas, y: CGFloat(pixels) / Brand.canvas)
        Brand.drawIcon(ctx)
        return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { FileHandle.standardError.write("usage: make-icon <iconset dir>\n".data(using: .utf8)!); exit(2) }
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            try png(points).write(to: out.appendingPathComponent("icon_\(points)x\(points).png"))
            try png(points * 2).write(to: out.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
        }
    }
}
