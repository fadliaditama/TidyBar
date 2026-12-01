// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TidyBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TidyBar", targets: ["TidyBar"])
    ],
    targets: [
        .executableTarget(
            name: "TidyBar",
            path: "Sources/TidyBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
