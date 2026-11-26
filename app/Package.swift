// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FluteBook",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FluteCore", targets: ["FluteCore"]),
        .library(name: "FluteEngine", targets: ["FluteEngine"]),
    ],
    dependencies: [
        .package(path: "Vendor/verovio"),
    ],
    targets: [
        // Pure logic: models, music theory, schedule, performance order, range fit, difficulty,
        // fingering, pitch detection, score following. No UI, fully unit-testable.
        .target(name: "FluteCore", path: "Sources/FluteCore"),
        // Engines with system/native deps: Verovio rendering, SQLite library store, audio.
        .target(
            name: "FluteEngine",
            dependencies: ["FluteCore", .product(name: "VerovioToolkit", package: "verovio")],
            path: "Sources/FluteEngine",
            linkerSettings: [.linkedLibrary("sqlite3"), .linkedLibrary("z")]
        ),
        .executableTarget(name: "vrvprobe", dependencies: ["FluteEngine"], path: "Sources/vrvprobe"),
        .executableTarget(name: "selftest", dependencies: ["FluteCore", "FluteEngine"], path: "Sources/selftest"),
        .testTarget(name: "FluteCoreTests", dependencies: ["FluteCore"], path: "Tests/FluteCoreTests"),
        .testTarget(name: "FluteEngineTests", dependencies: ["FluteCore", "FluteEngine"], path: "Tests/FluteEngineTests"),
    ],
    swiftLanguageModes: [.v5]
)
