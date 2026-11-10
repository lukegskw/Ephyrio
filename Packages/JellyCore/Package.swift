// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JellyCore",
    platforms: [.iOS(.v18), .tvOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "JellyCore", targets: ["JellyCore"]),
    ],
    targets: [
        .target(name: "JellyCore"),
        .testTarget(name: "JellyCoreTests", dependencies: ["JellyCore"]),
    ]
)
