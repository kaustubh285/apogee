// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Notch",
    platforms: [.macOS(.v14)],
    targets: [
        // UI-free logic (search providers, view model). Unit tested.
        .target(
            name: "NotchCore",
            path: "Sources/NotchCore"
        ),
        .executableTarget(
            name: "Notch",
            dependencies: ["NotchCore"],
            path: "Sources/Notch",
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOKit"),
            ]
        ),
        .testTarget(
            name: "NotchCoreTests",
            dependencies: ["NotchCore"],
            path: "Tests/NotchCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
