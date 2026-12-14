// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Minuto",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Minuto"),
        .testTarget(name: "MinutoTests", dependencies: ["Minuto"]),
    ]
)
