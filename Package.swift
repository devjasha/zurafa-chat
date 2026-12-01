// swift-tools-version:5.9
import PackageDescription

// The agent chat: its model, views and motion, for the Mac and iOS apps. Knows no Zurafa types; a host
// gives it an agent, a feed, a theme and what to do (ChatHost).
let package = Package(
    name: "AgentChat",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "AgentChat", targets: ["AgentChat"])],
    dependencies: [
        .package(url: "https://github.com/raspu/Highlightr", from: "2.2.1"),
    ],
    targets: [
        .target(name: "AgentChat",
                dependencies: [.product(name: "Highlightr", package: "Highlightr", condition: .when(platforms: [.macOS]))],
                resources: [.process("Resources")]),
        .testTarget(name: "AgentChatTests", dependencies: ["AgentChat"]),
    ]
)
