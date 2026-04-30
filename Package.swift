// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OvernightOatsLibs",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "OvernightOatsCore", targets: ["OvernightOatsCore"]),
        .library(name: "AudioCapture", targets: ["AudioCapture"]),
        .library(name: "Transcription", targets: ["Transcription"]),
        .library(name: "NotesProcessing", targets: ["NotesProcessing"]),
        .library(name: "Storage", targets: ["Storage"]),
        .executable(name: "oo-demo", targets: ["OvernightOatsCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/WhisperKit", from: "0.13.0"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
        .package(url: "https://github.com/mattt/ollama-swift", from: "1.5.0"),
    ],
    targets: [
        .target(
            name: "OvernightOatsCore",
            path: "Sources/OvernightOatsCore"
        ),
        .target(
            name: "AudioCapture",
            dependencies: ["OvernightOatsCore"],
            path: "Sources/AudioCapture"
        ),
        .target(
            name: "Transcription",
            dependencies: [
                "OvernightOatsCore",
                "AudioCapture",
                .product(name: "WhisperKit", package: "WhisperKit"),
            ],
            path: "Sources/Transcription"
        ),
        .target(
            name: "NotesProcessing",
            dependencies: [
                "OvernightOatsCore",
                .product(name: "Ollama", package: "ollama-swift"),
            ],
            path: "Sources/NotesProcessing"
        ),
        .target(
            name: "Storage",
            dependencies: [
                "OvernightOatsCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            path: "Sources/Storage"
        ),
        .executableTarget(
            name: "OvernightOatsCLI",
            dependencies: [
                "OvernightOatsCore",
                "Transcription",
                "NotesProcessing",
                "Storage",
            ],
            path: "Sources/OvernightOatsCLI"
        ),
        .testTarget(
            name: "AudioCaptureTests",
            dependencies: ["AudioCapture"],
            path: "Tests/AudioCaptureTests"
        ),
        .testTarget(
            name: "TranscriptionTests",
            dependencies: ["Transcription"],
            path: "Tests/TranscriptionTests"
        ),
        .testTarget(
            name: "NotesProcessingTests",
            dependencies: ["NotesProcessing"],
            path: "Tests/NotesProcessingTests"
        ),
        .testTarget(
            name: "StorageTests",
            dependencies: ["Storage"],
            path: "Tests/StorageTests"
        ),
    ]
)
