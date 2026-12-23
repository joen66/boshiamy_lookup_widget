// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BoshiamyLookup",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "BoshiamyCore",
            targets: ["BoshiamyCore"]
        ),
        .executable(
            name: "BoshiamyLookup",
            targets: ["BoshiamyLookup"]
        )
    ],
    targets: [
        .target(
            name: "BoshiamyCore",
            path: "Sources/BoshiamyCore"
        ),
        .executableTarget(
            name: "BoshiamyLookup",
            dependencies: ["BoshiamyCore"],
            path: "Sources/BoshiamyLookup",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "BoshiamyCoreTests",
            dependencies: ["BoshiamyCore"],
            path: "Tests/BoshiamyCoreTests"
        )
    ]
)
