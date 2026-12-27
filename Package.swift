// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tern",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Tern",
            path: "Sources/Tern",
            linkerSettings: [.linkedFramework("Quartz"), .linkedFramework("QuickLookThumbnailing"), .linkedFramework("NetFS")]
        )
    ]
)
