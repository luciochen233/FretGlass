// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FretGlass",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "FretGlass", resources: [.copy("Brand")]),
        .testTarget(name: "FretGlassTests", dependencies: ["FretGlass"])
    ]
)
