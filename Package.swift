// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DeskTag",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DeskTag", targets: ["DeskTag"])
    ],
    targets: [
        .executableTarget(
            name: "DeskTag",
            path: "Sources/DeskTag",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
