// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Clawd",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Clawd",
            path: "Sources/Clawd"
        ),
        .testTarget(
            name: "ClawdTests",
            dependencies: ["Clawd"],
            path: "Tests/ClawdTests"
        ),
    ]
)
