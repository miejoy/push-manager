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
        // Products define the executables and libraries a package produces, making them visible to other packages.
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
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "PushManager",
            dependencies: [
                .product(name: "TriggerableAction", package: "triggerable-action"),
                .product(name: "Logger", package: "logger"),
                .product(name: "AlertFlow", package: "alert-flow"),
                .product(name: "PresentFlow", package: "present-flow"),
                .product(name: "AutoConfig", package: "auto-config"),
            ]
        ),
        .testTarget(
            name: "PushManagerTests",
            dependencies: ["PushManager"]
        ),
    ]
)
