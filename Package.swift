// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "genA",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "genA", targets: ["genA"])
    ],
    targets: [
        .executableTarget(
            name: "genA",
            path: "Sources/genA",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
