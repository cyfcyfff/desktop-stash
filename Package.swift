// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DesktopStash",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DesktopStashCore",
            targets: ["DesktopStashCore"]
        ),
        .executable(
            name: "DesktopStashApp",
            targets: ["DesktopStashApp"]
        ),
        .executable(
            name: "DesktopStashVerify",
            targets: ["DesktopStashVerify"]
        )
    ],
    targets: [
        .target(
            name: "DesktopStashCore",
            path: "Sources/DesktopStashCore"
        ),
        .executableTarget(
            name: "DesktopStashApp",
            dependencies: ["DesktopStashCore"],
            path: "Sources/DesktopStashApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Quartz"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "DesktopStashVerify",
            dependencies: ["DesktopStashCore"],
            path: "Sources/DesktopStashVerify"
        )
    ]
)
