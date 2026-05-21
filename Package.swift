// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "Fluentify",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "OllamaClient", targets: ["OllamaClient"]),
        .library(name: "FluentifyCore", targets: ["FluentifyCore"]),
        .executable(name: "PromptLab", targets: ["PromptLab"]),
        .executable(name: "FluentifyApp", targets: ["FluentifyApp"]),
    ],
    targets: [
        .target(name: "OllamaClient"),
        .target(name: "FluentifyCore", dependencies: ["OllamaClient"]),
        .executableTarget(name: "PromptLab", dependencies: ["OllamaClient"]),
        .executableTarget(name: "FluentifyApp", dependencies: ["FluentifyCore", "OllamaClient"]),
        .testTarget(name: "OllamaClientTests", dependencies: ["OllamaClient"]),
        .testTarget(name: "FluentifyCoreTests", dependencies: ["FluentifyCore", "OllamaClient"]),
    ],
    swiftLanguageModes: [.v6]
)
