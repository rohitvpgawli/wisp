// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Wisp", platforms: [.macOS("26.0")], products: [.executable(name: "Wisp", targets: ["Wisp"])], targets: [.target(name: "WispCore"), .executableTarget(name: "Wisp", dependencies: ["WispCore"]), .testTarget(name: "WispCoreTests", dependencies: ["WispCore"])], swiftLanguageModes: [.v5])
