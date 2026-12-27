// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HeyLaras",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "HeyLaras", targets: ["HeyLaras"]),
        .library(name: "HeyLarasCore", targets: ["HeyLarasCore"])
    ],
    targets: [
        .target(
            name: "HeyLarasCore",
            path: "Sources/HeyLarasCore",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Carbon"),
                .linkedFramework("EventKit"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "HeyLaras",
            dependencies: ["HeyLarasCore"],
            path: "Sources/HeyLaras"
        ),
        .testTarget(
            name: "HeyLarasCoreTests",
            dependencies: ["HeyLarasCore"],
            path: "Tests/HeyLarasCoreTests"
        )
    ]
)
