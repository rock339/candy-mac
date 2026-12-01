// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CandyMac",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CandyMac", targets: ["CandyMac"])
    ],
    targets: [
        .executableTarget(
            name: "CandyMac",
            path: "Sources/CandyMac"
        )
    ]
)
