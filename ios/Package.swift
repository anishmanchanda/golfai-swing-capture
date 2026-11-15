// swift-tools-version:5.9
// Lets the swing rule run on the Mac, so it can be compared with the Kotlin version without a phone.
import PackageDescription

let package = Package(
    name: "SwingCapture",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "SwingCore", path: "Core"),
        .executableTarget(name: "replay", dependencies: ["SwingCore"], path: "Replay"),
        .executableTarget(name: "visionpose", dependencies: ["SwingCore"], path: "VisionPoseTool"),
        .executableTarget(name: "swingnetcheck", dependencies: ["SwingCore"], path: "SwingNetCheck"),
    ]
)
