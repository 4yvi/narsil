// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Console",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.14.0")
    ],
    targets: [
        // Projects, sessions and Claude Code statuses. No UI, unit-tested.
        .target(name: "ConsoleCore"),
        .executableTarget(name: "Console", dependencies: [
            "ConsoleCore",
            .product(name: "SwiftTerm", package: "SwiftTerm")
        ]),
        .testTarget(name: "ConsoleCoreTests", dependencies: ["ConsoleCore"])
    ]
)
