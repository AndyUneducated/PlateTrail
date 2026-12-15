// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PlateTrail",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "RecognitionPipeline", targets: ["RecognitionPipeline"]),
        .library(name: "PlateKit", targets: ["PlateKit"]),
        .library(name: "PlateStore", targets: ["PlateStore"]),
        .executable(name: "plate-bench", targets: ["plate-bench"]),
    ],
    targets: [
        .target(name: "RecognitionPipeline"),
        .target(name: "PlateKit", dependencies: ["RecognitionPipeline"]),
        .target(name: "PlateStore"),
        .target(name: "BenchCore", dependencies: ["RecognitionPipeline", "PlateKit"]),
        .executableTarget(name: "plate-bench", dependencies: ["BenchCore"]),
        .target(name: "TestSupport", dependencies: ["RecognitionPipeline"], path: "Tests/Support"),
        .testTarget(name: "RecognitionPipelineTests", dependencies: ["RecognitionPipeline", "TestSupport"]),
        .testTarget(name: "PlateKitTests", dependencies: ["PlateKit", "TestSupport"]),
        .testTarget(name: "PlateStoreTests", dependencies: ["PlateStore"]),
        .testTarget(name: "BenchCoreTests", dependencies: ["BenchCore", "TestSupport"]),
    ],
    swiftLanguageModes: [.v6]
)
