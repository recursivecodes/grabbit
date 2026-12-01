// swift-tools-version:6.0
// For tests only: `swift test` (or `make test`). The app itself is built by
// build.sh with swiftc; this package compiles the same sources, minus the
// main.swift entry point, as a library the tests can `@testable import`.
import PackageDescription

let package = Package(
    name: "Grabbit",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "GrabbitCore",
            path: "Sources",
            exclude: ["main.swift"],
            // Same as build.sh: the app's sources predate Swift 6's strict
            // concurrency checks, so don't drown test output in their warnings.
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-suppress-warnings"])],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .testTarget(
            name: "GrabbitTests",
            dependencies: ["GrabbitCore"],
            path: "Tests/GrabbitTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
