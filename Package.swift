// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FramePress",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "FramePressCore",
            targets: ["FramePressCore"]
        ),
        .executable(
            name: "FramePress",
            targets: ["FramePress"]
        )
    ],
    targets: [
        .target(
            name: "FramePressCore",
            path: "FramePress/Sources/FramePressCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AVKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("Vision")
            ]
        ),
        .executableTarget(
            name: "FramePress",
            dependencies: ["FramePressCore"],
            path: "FramePress/Sources/FramePressApp",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "FramePressTests",
            dependencies: ["FramePressCore"],
            path: "Tests/FramePressTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
