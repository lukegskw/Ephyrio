// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JellyCore",
    platforms: [.iOS(.v18), .tvOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "JellyCore", targets: ["JellyCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jellyfin/jellyfin-sdk-swift", from: "3.4.0"),
    ],
    targets: [
        .target(
            name: "JellyCore",
            dependencies: [
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
            ]
        ),
        .testTarget(
            name: "JellyCoreTests",
            dependencies: ["JellyCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
