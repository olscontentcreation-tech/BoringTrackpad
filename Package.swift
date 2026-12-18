// swift-tools-version: 5.8
import PackageDescription

let package = Package(
    name: "EdgeSlide",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "EdgeSlide", targets: ["EdgeSlide"])
    ],
    targets: [
        .executableTarget(name: "EdgeSlide")
    ]
)
