// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PinTodo",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PinTodoCore"),
        .executableTarget(name: "PinTodo", dependencies: ["PinTodoCore"]),
        .testTarget(name: "PinTodoCoreTests", dependencies: ["PinTodoCore"], resources: [.copy("spec-tests")]),
    ]
)
