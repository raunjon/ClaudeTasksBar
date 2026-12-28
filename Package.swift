// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudeTasksBar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Shared", path: "Sources/Shared"),
        .executableTarget(name: "ClaudeTasksBar", dependencies: ["Shared"], path: "Sources/ClaudeTasksBar"),
        // Packaged by build.sh as ClaudeTasksBar.app/Contents/PlugIns/ClaudeTasksWidget.appex
        .executableTarget(
            name: "ClaudeTasksWidget", dependencies: ["Shared"], path: "Sources/ClaudeTasksWidget",
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            // Same entry point Xcode gives app extensions; without it the system can't load the widget.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-application_extension"])]
        ),
    ]
)
