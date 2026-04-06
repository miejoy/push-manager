// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "push-manager",
    platforms: [
       .macOS(.v14),
       .iOS(.v17),
       .tvOS(.v17),
       .watchOS(.v10)
    ],
    products: [
        .library(
            name: "PushManager",
            targets: ["PushManager"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/miejoy/triggerable-action.git", branch: "main"),
        .package(url: "https://github.com/miejoy/logger.git", branch: "main"),
        .package(url: "https://github.com/miejoy/alert-flow.git", branch: "main"),
        .package(url: "https://github.com/miejoy/present-flow.git", branch: "main"),
        .package(url: "https://github.com/miejoy/auto-config.git", branch: "main"),
        .package(url: "https://github.com/miejoy/view-flow.git", branch: "main"),
    ],
    targets: [
        .target(
            name: "PushManager",
            dependencies: [
                .product(name: "TriggerableAction", package: "triggerable-action"),
                .product(name: "Logger", package: "logger"),
                .product(name: "AlertFlow", package: "alert-flow"),
                .product(name: "PresentFlow", package: "present-flow"),
                .product(name: "AutoConfig", package: "auto-config"),
                .product(name: "ViewFlow", package: "view-flow"),
            ]
        ),
        .testTarget(
            name: "PushManagerTests",
            dependencies: ["PushManager"]
        ),
    ]
)
