// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PadDock",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "PadDock")],
    swiftLanguageModes: [.v5]
)
