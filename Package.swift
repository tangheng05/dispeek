// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "dispeek",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "DispeekCore"),
        .executableTarget(name: "DispeekApp", dependencies: ["DispeekCore"]),
        .testTarget(name: "DispeekCoreTests", dependencies: ["DispeekCore"], resources: [.copy("Fixtures")]),
    ]
)
