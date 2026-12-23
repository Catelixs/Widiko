// swift-tools-version: 5.9
import PackageDescription

// Widiko: desktop widgets for the Mac. No other packages are needed.
let package = Package(
    name: "Widiko",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "Widiko", path: "Sources/Widiko")]
)
