// swift-tools-version:6.2
import Foundation
import PackageDescription

// scripts/build-native.sh puts the libraries of the helpers there. Without them everything else still builds: the app
// dictates with Apple's recognition only and reads with the voices of macOS only.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

/// A program of its own for the work of a library, or nothing without the library. Only its headers are used: the program
/// loads the library itself, after it has shut the network.
func helper(_ name: String, path: String, library: String) -> [Target] {
    let file = "Vendor/\(library).xcframework"
    guard FileManager.default.fileExists(atPath: root + "/" + file) else { return [] }
    return [
        .binaryTarget(name: library, path: file),
        .executableTarget(
            name: name, dependencies: ["SpeechCore", .byName(name: library)], path: path,
            linkerSettings: [.unsafeFlags(["-Xlinker", "-dead_strip_dylibs"])]
        )
    ]
}

let package = Package(
    name: "Console",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.14.0")
    ],
    targets: [
        // Projects, sessions and Claude Code statuses. No UI, unit-tested.
        .target(name: "ConsoleCore"),
        // What the app and its helpers share: phrases, their pipe, the files of the models, the shut network. Unit-tested.
        .target(name: "SpeechCore"),
        .executableTarget(name: "Console", dependencies: [
            "ConsoleCore",
            "SpeechCore",
            .product(name: "SwiftTerm", package: "SwiftTerm")
        ]),
        .testTarget(name: "ConsoleCoreTests", dependencies: ["ConsoleCore"]),
        .testTarget(name: "SpeechCoreTests", dependencies: ["SpeechCore"])
    ]
    // GigaAM and GigaEdge.
    + helper("narsil-speech", path: "Sources/NarsilSpeech", library: "onnxruntime")
    + helper("narsil-voice", path: "Sources/NarsilVoice", library: "audiocpp")
)
