// swift-tools-version: 5.10
import PackageDescription

// No third-party packages: everything here is Astro's own code or part of macOS.
let package = Package(
    name: "Astro",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AstroCore"),
        .executableTarget(name: "Astro", dependencies: ["AstroCore"]),
    ]
)
