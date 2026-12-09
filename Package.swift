// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "circvs",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.115.0"),
    ],
    targets: [
        .target(name: "RaceEngine"),
        .executableTarget(
            name: "App",
            dependencies: [
                "RaceEngine",
                .product(name: "Vapor", package: "vapor"),
            ]
        ),
        .testTarget(name: "RaceEngineTests", dependencies: ["RaceEngine"]),
        .testTarget(
            name: "AppTests",
            dependencies: [
                "App",
                .product(name: "VaporTesting", package: "vapor"),
            ]
        ),
    ]
)
