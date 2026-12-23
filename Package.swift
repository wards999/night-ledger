// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NightLedger",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "SleepCore"),
        .executableTarget(name: "NightLedger", dependencies: ["SleepCore"]),
        .testTarget(name: "SleepCoreTests", dependencies: ["SleepCore"]),
    ],
    swiftLanguageModes: [.v5]
)
