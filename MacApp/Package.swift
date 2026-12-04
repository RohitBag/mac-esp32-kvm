// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MacKVM",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MacKVM", targets: ["MacKVM"])
    ],
    targets: [
        .executableTarget(
            name: "MacKVM",
            path: "Sources/MacKVM",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOKit"),
                .linkedFramework("Network"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "MacKVMTests",
            dependencies: ["MacKVM"],
            path: "Tests/MacKVMTests"
        )
    ]
)
