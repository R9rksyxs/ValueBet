// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ValueBet",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ValueCore"),
        .executableTarget(name: "ValueBet", dependencies: ["ValueCore"]),
        .testTarget(name: "ValueCoreTests", dependencies: ["ValueCore"]),
    ]
)
