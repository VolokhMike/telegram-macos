// swift-tools-version:5.9

import PackageDescription

#if os(macOS)
let portableOnly = Context.environment["LOOM_PORTABLE"] == "1"
#else
let portableOnly = true
#endif

let deps: [(String, String)] = [
    ("SharedCore", "../SharedCore"),
    ("InputDataUI", "../InputDataUI"),
    ("TelegramTheme", "../TelegramTheme"),
]

let services = Target.Dependency.product(name: "PlatformServices", package: "PlatformServices")
#if os(Linux) || os(Windows)
let isolation: [Target.Dependency] = [.product(name: "IsolatedProcess", package: "PlatformIsolation")]
#else
let isolation: [Target.Dependency] = []
#endif

let bulk: [Target.Dependency] = portableOnly ? [] : [.product(name: "IsolatedBulk", package: "PlatformMac", condition: .when(platforms: [.macOS]))]
#if os(Windows)
let posixSources = ["ModelPreviewFailurePolicy.swift", "ModelPreviewHelper.swift", "ModelPreviewRemote.swift"]
let posixTests = ["ModelPreviewAdmissionTests.swift", "ModelPreviewBytesTests.swift", "ModelPreviewRemoteTests.swift"]
let hasScreens = false
#else
let posixSources: [String] = []
let posixTests: [String] = []
let hasScreens = !portableOnly || Context.environment["TELEGRAM_ENGINE"]?.isEmpty == false
#endif

let importer: [Target.Dependency] = portableOnly ? [] : ["ModelPreviewImport", services, .product(name: "Loom3D", package: "Loom")]
let importerTests = portableOnly ? ["ModelPreviewCoreTests.swift", "ModelPreviewGLTFTests.swift", "ModelPreviewImportServiceTests.swift", "ModelPreviewImporterTests.swift"] : []

let targets: [Target] = [
    .target(name: "ModelPreviewPolicy"),
    .target(name: "ModelPreviewMessages", dependencies: [
        "ModelPreviewPolicy", services, .product(name: "LoomModelPayload", package: "Loom"),
    ]),
    .target(name: "ModelPreviewGLTF", dependencies: [
        "ModelPreviewMessages", "ModelPreviewReaders", services, .product(name: "LoomGLTF", package: "Loom"),
    ]),
    .testTarget(name: "ModelPreviewMessagesTests", dependencies: [
        "ModelPreviewMessages", "ModelPreviewGLTF", "ModelPreviewPolicy", "ModelPreviewReaders", services, .product(name: "Loom3D", package: "Loom"),
    ] + isolation),
    .testTarget(name: "ModelPreviewPolicyTests", dependencies: ["ModelPreviewPolicy"]),
    .target(name: "ModelPreviewReaders", dependencies: [
        .product(name: "LoomModelPayload", package: "Loom"),
    ]),
    .testTarget(name: "ModelPreviewReadersTests", dependencies: [
        "ModelPreviewReaders",
        .product(name: "LoomGLTF", package: "Loom"),
        .product(name: "LoomModelPayload", package: "Loom"),
    ], exclude: ["Fixtures"]),
    .target(name: "ModelPreviewCore", dependencies: [
        "ModelPreviewPolicy", "ModelPreviewMessages", services,
        .product(name: "ContentDigest", package: "BoundedInflate"),
        .product(name: "LoomModelPayload", package: "Loom"),
    ] + bulk, exclude: posixSources),
    .testTarget(name: "ModelPreviewCoreTests", dependencies: ["ModelPreviewCore"] + importer, exclude: ["Fixtures"] + importerTests),
    .testTarget(name: "ModelPreviewClientTests", dependencies: [
        "ModelPreviewCore", services,
    ] + bulk, exclude: posixTests),
]

let screenPackages: [Package.Dependency] = hasScreens ? [.package(name: "LoomTelegram", path: "../LoomTelegram")] + deps.map { .package(name: $0.0, path: $0.1) } : []
let screenTargets: [Target] = hasScreens ? [
    .target(
        name: "ModelPreviewUI",
        dependencies: [
            "ModelPreviewCore",
            .product(name: "PlatformServices", package: "PlatformServices"),
            .product(name: "LoomCore", package: "Loom"),
            .product(name: "LoomUI", package: "Loom"),
        ] + deps.map { .product(name: $0.0, package: $0.0, condition: nil) },
        path: "Sources/ModelPreviewUI",
        exclude: ["Loom"], plugins: [.plugin(name: "LoomScreensPlugin", package: "LoomTelegram")]),
    .testTarget(
        name: "ModelPreviewUITests",
        dependencies: [
            "ModelPreviewCore",
            "ModelPreviewUI",
            .product(name: "PlatformServices", package: "PlatformServices"),
        ],
        path: "Tests/ModelPreviewUITests"),
] : []

let macProducts: [Product] = portableOnly ? [] : [.library(name: "ModelPreviewImport", targets: ["ModelPreviewImport"])]
let macPackages: [Package.Dependency] = portableOnly ? [] : [.package(name: "PlatformMac", path: "../PlatformMac")]
let macTargets: [Target] = portableOnly ? [] : [
    .target(
        name: "ModelPreviewImport",
        dependencies: [
            "ModelPreviewCore",
            "ModelPreviewReaders",
            .product(name: "IsolatedXPC", package: "PlatformMac"),
            .product(name: "PlatformRasterMac", package: "PlatformMac"),
            .product(name: "PlatformServices", package: "PlatformServices"),
            "ModelPreviewGLTF",
        ],
        path: "Sources/ModelPreviewImport"),
]

let package = Package(
    name: "ModelPreviewUI",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(name: "ModelPreviewMessages", targets: ["ModelPreviewMessages"]),
        .library(name: "ModelPreviewCore", targets: ["ModelPreviewCore"]),
    ] + (hasScreens ? [.library(name: "ModelPreviewUI", targets: ["ModelPreviewUI", "ModelPreviewCore"])] : []) + macProducts,
    dependencies: [
        .package(name: "Loom", path: "../Loom"),
        .package(name: "PlatformServices", path: "../PlatformServices"),
        .package(name: "BoundedInflate", path: "../BoundedInflate"),
    ] + screenPackages + macPackages,
    targets: targets + screenTargets + macTargets
)

#if os(Linux) || os(Windows)
package.dependencies.append(.package(name: "PlatformIsolation", path: "../PlatformIsolation"))
package.products.append(.executable(name: "ModelPreviewService", targets: ["ModelPreviewService"]))
package.targets.append(.executableTarget(name: "ModelPreviewService", dependencies: [
    "ModelPreviewMessages", "ModelPreviewGLTF", services,
] + isolation))
#endif
