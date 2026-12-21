// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Apogee",
    platforms: [.macOS(.v14)],
    targets: [
        // UI-free logic (search providers, view model). Unit tested.
        .target(
            name: "ApogeeCore",
            path: "Sources/ApogeeCore"
        ),
        .executableTarget(
            name: "Apogee",
            dependencies: ["ApogeeCore"],
            path: "Sources/Apogee",
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOKit"),
            ]
        ),
        .testTarget(
            name: "ApogeeCoreTests",
            dependencies: ["ApogeeCore"],
            path: "Tests/ApogeeCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
