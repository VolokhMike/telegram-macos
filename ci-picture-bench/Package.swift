// swift-tools-version:5.9
import PackageDescription
let portable: [SwiftSetting] = [.define("LOOM_PORTABLE"), .unsafeFlags(["-g", "-package-name", "loom"])]
let package = Package(name: "mini", targets: [
    .target(name: "LoomGeometry", swiftSettings: portable), .target(name: "LoomCore", dependencies: ["LoomGeometry"], swiftSettings: portable),
    .target(name: "Old", dependencies: ["LoomCore", "LoomGeometry"], swiftSettings: portable), .target(name: "New", dependencies: ["LoomCore", "LoomGeometry"], swiftSettings: portable),
    .executableTarget(name: "bench", dependencies: ["Old", "New"]),
])
