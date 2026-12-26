// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CCM",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CCMCore"),
        .executableTarget(
            name: "CCM",
            dependencies: ["CCMCore"]
        ),
        // Hand-rolled test runner (executable). XCTest / Swift Testing are
        // unavailable under Command Line Tools (no Xcode), so tests run via
        // `swift run CCMCoreTests`.
        .executableTarget(
            name: "CCMCoreTests",
            dependencies: ["CCMCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
