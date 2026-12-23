// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WorkspaceManagerMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "WorkspaceManagerCore", targets: ["WorkspaceManagerCore"]),
        .executable(name: "WorkspaceManagerPro", targets: ["WorkspaceManagerPro"])
    ],
    targets: [
        .target(
            name: "WorkspaceManagerCore",
            path: "Sources/WorkspaceManagerCore"
        ),
        .executableTarget(
            name: "WorkspaceManagerPro",
            dependencies: ["WorkspaceManagerCore"],
            path: "Sources/WorkspaceManagerPro",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("Quartz"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("WebKit")
            ]
        ),
        .executableTarget(
            name: "WorkspaceManagerCoreTestRunner",
            dependencies: ["WorkspaceManagerCore"],
            path: "Tests/WorkspaceManagerCoreTests"
        )
    ]
)
