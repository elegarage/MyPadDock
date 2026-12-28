// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MyPadDock",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "MyPadDock")],
    swiftLanguageModes: [.v5]
)
