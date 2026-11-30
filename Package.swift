// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrackpadStrings",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "TrackpadStrings", resources: [.copy("Brand")]),
        .testTarget(name: "TrackpadStringsTests", dependencies: ["TrackpadStrings"])
    ]
)
