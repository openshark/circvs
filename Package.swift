// swift-tools-version:6.0
import Foundation
import PackageDescription

// Debug test builds spend nearly all their time playing races; `make test` and `make series` set this.
let engineSettings: [SwiftSetting] = ProcessInfo.processInfo.environment["FAST_ENGINE"] == nil ? [] : [.unsafeFlags(["-O"])]

let package = Package(
    name: "circvs",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.115.0"),
        .package(url: "https://github.com/vapor/fluent.git", from: "4.12.0"),
        .package(url: "https://github.com/vapor/fluent-postgres-driver.git", from: "2.10.0"),
        .package(url: "https://github.com/vapor/fluent-sqlite-driver.git", from: "4.8.0"),
        .package(url: "https://github.com/swift-server/swift-webauthn.git", exact: "1.0.0-beta.4"),
        .package(url: "https://github.com/vapor/jwt.git", from: "5.2.0"),
    ],
    targets: [
        .target(name: "RaceEngine", swiftSettings: engineSettings),
        .executableTarget(
            name: "App",
            dependencies: [
                "RaceEngine",
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Fluent", package: "fluent"),
                .product(name: "FluentPostgresDriver", package: "fluent-postgres-driver"),
                .product(name: "FluentSQLiteDriver", package: "fluent-sqlite-driver"),
                .product(name: "WebAuthn", package: "swift-webauthn"),
                .product(name: "JWT", package: "jwt"),
            ]
        ),
        .executableTarget(name: "SimRun", dependencies: ["RaceEngine"]),
        .testTarget(name: "RaceEngineTests", dependencies: ["RaceEngine"]),
        .testTarget(
            name: "AppTests",
            dependencies: [
                "App",
                .product(name: "VaporTesting", package: "vapor"),
                .product(name: "WebAuthn", package: "swift-webauthn"),
                .product(name: "JWT", package: "jwt"),
            ]
        ),
    ]
)
