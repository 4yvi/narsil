// swift-tools-version:6.2
import Foundation
import PackageDescription

// scripts/build-native.sh puts ONNX Runtime there. Without it everything else still builds and the app dictates with
// Apple's recognition only.
let library = "Vendor/onnxruntime.xcframework"
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
// GigaAM, in a process of its own.
let helper: [Target] = FileManager.default.fileExists(atPath: root + "/" + library) ? [
    .binaryTarget(name: "onnxruntime", path: library),
    // Only the headers are used: the program loads the library itself, after it has shut the network.
    .executableTarget(
        name: "narsil-speech", dependencies: ["SpeechCore", "onnxruntime"], path: "Sources/NarsilSpeech",
        linkerSettings: [.unsafeFlags(["-Xlinker", "-dead_strip_dylibs"])]
    )
] : []

let package = Package(
    name: "Console",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.14.0")
    ],
    targets: [
        // Projects, sessions and Claude Code statuses. No UI, unit-tested.
        .target(name: "ConsoleCore"),
        // What the app and its speech helper share: phrases, their pipe, the files of the model. Unit-tested.
        .target(name: "SpeechCore"),
        .executableTarget(name: "Console", dependencies: [
            "ConsoleCore",
            "SpeechCore",
            .product(name: "SwiftTerm", package: "SwiftTerm")
        ]),
        .testTarget(name: "ConsoleCoreTests", dependencies: ["ConsoleCore"]),
        .testTarget(name: "SpeechCoreTests", dependencies: ["SpeechCore"])
    ] + helper
)
