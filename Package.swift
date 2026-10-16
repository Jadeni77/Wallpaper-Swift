// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LiveDesk",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "LiveDeskCore"),
        .executableTarget(
            name: "LiveDesk",
            dependencies: ["LiveDeskCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "LiveDeskCoreTests", dependencies: ["LiveDeskCore"]),
    ]
)
