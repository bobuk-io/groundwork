// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Groundwork",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/bobuk-io/BobukKit.git", branch: "main")],
    targets: [
        // Pure logic: the checks, what they find and the steps that fix it. No AppKit.
        .target(name: "GroundworkCore", dependencies: [.product(name: "BobukCore", package: "BobukKit")],
                path: "Sources/GroundworkCore",
                resources: [.process("Resources")],
                swiftSettings: [.swiftLanguageMode(.v5)]),
        // The checklist window, Settings and `--check` for a terminal.
        .executableTarget(name: "Groundwork", dependencies: ["GroundworkCore",
                                                             .product(name: "BobukCore", package: "BobukKit"),
                                                             .product(name: "BobukSystem", package: "BobukKit"),
                                                             .product(name: "BobukUI", package: "BobukKit")],
                          path: "Sources/Groundwork",
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "GroundworkAppTests", dependencies: ["Groundwork", "GroundworkCore",
                                                               .product(name: "BobukUI", package: "BobukKit"),
                                                               .product(name: "BobukTestSupport", package: "BobukKit")],
                    path: "Tests/GroundworkAppTests",
                    swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "GroundworkCoreTests", dependencies: ["GroundworkCore",
                                                                .product(name: "BobukTestSupport", package: "BobukKit")],
                    path: "Tests/GroundworkCoreTests",
                    swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
