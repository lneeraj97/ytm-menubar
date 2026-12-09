// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "YTMMenubar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "YTMMenubar"),
        .testTarget(name: "YTMMenubarTests", dependencies: ["YTMMenubar"]),
    ]
)
