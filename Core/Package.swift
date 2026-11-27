// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SnipGoCore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "SnipGoCore", targets: ["SnipGoCore"])],
    targets: [
        .target(name: "SnipGoCore"),
        .testTarget(name: "SnipGoCoreTests", dependencies: ["SnipGoCore"]),
    ]
)
