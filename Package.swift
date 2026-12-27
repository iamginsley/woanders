// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Woanders",
    defaultLocalization: "de",
    platforms: [.macOS("26.0")],
    products: [.library(name: "WoandersCore", targets: ["WoandersCore"])],
    targets: [
        // Device access and pure logic, no UI. Shared by the app and the command line tool.
        .target(name: "WoandersCore"),
        // Command line tool.
        .executableTarget(name: "woanders", dependencies: ["WoandersCore"]),
        .testTarget(name: "WoandersCoreTests", dependencies: ["WoandersCore"]),
    ],
    swiftLanguageModes: [.v6]
)
