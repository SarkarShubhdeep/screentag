// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "screentag",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "screentag", targets: ["screentag"]),
    ],
    targets: [
        .target(name: "ScreentagCore"),
        .executableTarget(name: "screentag", dependencies: ["ScreentagCore"]),
        .testTarget(name: "ScreentagCoreTests", dependencies: ["ScreentagCore"]),
    ]
)
