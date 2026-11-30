// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrackpadStrings",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "TrackpadStrings"),
        .testTarget(name: "TrackpadStringsTests", dependencies: ["TrackpadStrings"])
    ]
)
