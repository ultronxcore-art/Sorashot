// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SoraShot",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SoraShot", targets: ["SoraShot"])
    ],
    targets: [
        .executableTarget(
            name: "SoraShot",
            path: "Sources/SoraShot",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Carbon"),
                .linkedFramework("Accelerate")
            ]
        ),
        .testTarget(
            name: "SoraShotTests",
            dependencies: ["SoraShot"],
            path: "Tests/SoraShotTests"
        )
    ]
)
