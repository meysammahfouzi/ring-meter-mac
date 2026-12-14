// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RingMeter",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "RingMeter",
            path: "Sources/RingMeter"
        ),
        .testTarget(
            name: "RingMeterTests",
            dependencies: ["RingMeter"],
            path: "Tests/RingMeterTests"
        )
    ]
)
