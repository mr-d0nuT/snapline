// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Snapline",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Snapline", targets: ["Snapline"]),
        .executable(name: "SnaplineCoreChecks", targets: ["SnaplineCoreChecks"])
    ],
    targets: [
        .target(
            name: "SnaplineCore",
            path: "Sources/SnaplineCore"
        ),
        .executableTarget(
            name: "Snapline",
            dependencies: ["SnaplineCore"],
            path: "Sources/Snapline",
            exclude: ["Resources"]
        ),
        .executableTarget(
            name: "SnaplineCoreChecks",
            dependencies: ["SnaplineCore"],
            path: "Tests/SnaplineCoreTests"
        )
    ]
)
