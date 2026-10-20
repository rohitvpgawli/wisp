// swift-tools-version: 6.1
import PackageDescription
// FluidAudio runs the optional Accurate model (NVIDIA Parakeet) on the Neural Engine. It's Wisp's one outside library,
// pinned to an exact version; bump it only after re-running `scripts/eval.py --engine compare`. Its NeMo text-normalization
// engine (an 8 MB prebuilt Rust library, for text to speech) is left out with `traits: []`.
let package = Package(name: "Wisp", platforms: [.macOS("26.0")], products: [.executable(name: "Wisp", targets: ["Wisp"])],
                      dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5", traits: [])],
                      targets: [.target(name: "WispCore"), .executableTarget(name: "Wisp", dependencies: ["WispCore", .product(name: "FluidAudio", package: "FluidAudio")]), .testTarget(name: "WispCoreTests", dependencies: ["WispCore"])], swiftLanguageModes: [.v5])
