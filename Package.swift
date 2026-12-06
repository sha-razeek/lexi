// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lexi",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Lexi", targets: ["Lexi"])
    ],
    targets: [
        .executableTarget(
            name: "Lexi",
            path: "Sources/Lexi",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
