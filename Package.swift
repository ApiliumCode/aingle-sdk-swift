// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.
//
// AIngleSDK version: 0.2.0

import PackageDescription

let package = Package(
    name: "AIngleSDK",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v8)
    ],
    products: [
        .library(
            name: "AIngleSDK",
            targets: ["AIngleSDK"]
        ),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "AIngleSDK",
            dependencies: [],
            path: "Sources/AIngleSDK"
        ),
        .testTarget(
            name: "AIngleSDKTests",
            dependencies: ["AIngleSDK"],
            path: "Tests/AIngleSDKTests"
        ),
    ]
)
