// swift-tools-version: 6.0
// Transcribes Wisp's Diagnostics recordings with Parakeet, for scripts/eval.py --engine.
// A separate package so the app itself stays free of third-party dependencies until we decide to ship Parakeet.
import PackageDescription
let package = Package(
    name: "ParakeetEval",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5")],
    targets: [.executableTarget(name: "parakeet-eval", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])]
)
