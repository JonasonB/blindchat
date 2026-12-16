// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BlindChat",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "BlindChat",
            path: "Sources/BlindChat",
            swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                // ActivityKit gibt es erst ab macOS 27.3 – schwach linken, damit die App ab macOS 14 startet.
                .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "ActivityKit"]),
            ]
        )
    ]
)
