// swift-tools-version: 5.8
import PackageDescription

let package = Package(
    name: "BoringTrackpad",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "BoringTrackpad", targets: ["BoringTrackpad"])
    ],
    targets: [
        .executableTarget(name: "BoringTrackpad")
    ]
)
