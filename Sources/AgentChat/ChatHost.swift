#if os(macOS)
import SwiftUI

/// What a terminal does for the chat of one of its panes.
public struct ChatHost {
    /// Types a message into the agent: a bracketed paste, then Return on its own.
    let send: (String) -> Void
    /// Presses keys one after another, a moment apart, so a full-screen prompt keeps up.
    let press: ([String]) -> Void
    let answerPermission: (Bool) -> Void
    /// Answers permission prompt `prompt` with `key`: an option's number, or "no". The host types it
    /// only while the pane still shows that prompt's menu. Nil: only Yes and No, through `answerPermission`.
    let answerOption: ((_ key: String, _ prompt: String) -> Void)?
    let showTerminal: () -> Void
    /// Opens a file the agent changed.
    let open: (String) -> Void
    /// Changes what a running Claude Code works with; false when it could not. Nil shows the settings only.
    let change: ((AgentSettings) async -> Bool)?
    /// Puts the chat in the named Zur's crew, for a message that tags it (`chatZurs`).
    let joinZur: ((String) -> Void)?
    /// Copies an attached file to the machine the agent runs on and gives its path there (a remote workspace's host).
    /// Nil: the agent reads files where they are.
    let upload: ((URL) async throws -> String)?

    public init(send: @escaping (String) -> Void, press: @escaping ([String]) -> Void, answerPermission: @escaping (Bool) -> Void,
                showTerminal: @escaping () -> Void, open: @escaping (String) -> Void, change: ((AgentSettings) async -> Bool)? = nil,
                joinZur: ((String) -> Void)? = nil, answerOption: ((_ key: String, _ prompt: String) -> Void)? = nil,
                upload: ((URL) async throws -> String)? = nil) {
        (self.send, self.press, self.answerPermission, self.showTerminal, self.open, self.change) = (send, press, answerPermission, showTerminal, open, change)
        (self.joinZur, self.answerOption, self.upload) = (joinZur, answerOption, upload)
    }
}

/// The agent a pane runs, as its terminal knows it.
public struct ChatAgent: Equatable {
    public enum State { case idle, working, blocked }
    /// claude, codex or pi for an agent with commands and models to offer; anything else has none.
    let id: String
    let name: String
    let icon: ChatIcon
    let dir: String?
    /// The folder's name when its path is unknown.
    let folder: String
    let state: State
    /// What it says it is doing or waiting for.
    let message: String?
    /// It waits on a permission prompt that `ChatHost.answerPermission` can answer.
    let asksPermission: Bool
    /// That prompt, with what it asks and its menu, from a host that knows them.
    let permission: ChatPermission?
    var live: Bool { state != .idle }

    public init(id: String, name: String, icon: ChatIcon? = nil, dir: String?, folder: String = "~", state: State, message: String? = nil, asksPermission: Bool = false,
                permission: ChatPermission? = nil) {
        (self.id, self.name, self.icon, self.dir, self.folder) = (id, name, icon ?? .of(id), dir, folder)
        (self.state, self.message, self.asksPermission, self.permission) = (state, message, asksPermission, permission)
    }
}

/// A permission prompt the chat shows as a card: what it asks to do and, once the terminal shows it, its menu.
public struct ChatPermission: Equatable {
    /// The prompt's id: answers name it, so they reach only this prompt.
    let prompt: String
    /// What it wants, in words ("Run a command", "Edit notes.txt").
    let title: String?
    /// The command, file or address.
    let detail: String?
    /// The menu's labels, numbered from 1 as in the terminal; empty until the menu is on screen.
    let options: [String]
    /// A warning under an option, by its number (Codex's "always" writes the user's global Codex rules).
    let warnings: [Int: String]

    public init(prompt: String, title: String? = nil, detail: String? = nil, options: [String] = [], warnings: [Int: String] = [:]) {
        (self.prompt, self.title, self.detail, self.options, self.warnings) = (prompt, title, detail, options, warnings)
    }
}

/// An agent's mark: a template image, else an SF Symbol, in a color or the theme's ink.
public struct ChatIcon: Equatable {
    let image: NSImage?
    let symbol: String
    let color: UInt32?

    public init(image: NSImage?, symbol: String, color: UInt32?) { (self.image, self.symbol, self.color) = (image, symbol, color) }

    /// The marks the package ships.
    public static func of(_ agent: String) -> ChatIcon { brands[agent] ?? ChatIcon(image: nil, symbol: "terminal", color: nil) }

    private static let brands: [String: ChatIcon] = [("claude", "claude", 0xD97757), ("codex", "openai", nil), ("gemini", "googlegemini", 0x8E75B2), ("pi", "pi", 0x7394EB)]
        .reduce(into: [:]) { (out, brand: (agent: String, file: String, color: UInt32?)) in
            let image = Bundle.module.url(forResource: brand.file, withExtension: "svg").flatMap { NSImage(contentsOf: $0) }
            image?.isTemplate = true
            out[brand.agent] = ChatIcon(image: image, symbol: "terminal", color: brand.color)
        }
}

/// The chat's colors; Zurafa's unless the host sets `current`, which is asked on every draw.
public struct ChatTheme {
    public var ink = adaptive(light: NSColor(srgbRed: 0.16, green: 0.18, blue: 0.21, alpha: 1), dark: NSColor(srgbRed: 0.90, green: 0.93, blue: 0.95, alpha: 1))
    public var inkSoft = adaptive(light: NSColor(srgbRed: 0.45, green: 0.46, blue: 0.48, alpha: 1), dark: NSColor(srgbRed: 0.62, green: 0.70, blue: 0.74, alpha: 1))
    public var accent = Color(red: 0.45, green: 0.58, blue: 0.92)
    public var background = adaptive(light: NSColor(srgbRed: 0.90, green: 0.92, blue: 0.94, alpha: 1), dark: NSColor(srgbRed: 0.08, green: 0.11, blue: 0.14, alpha: 1))
    public var paneStroke = adaptive(light: NSColor.white.withAlphaComponent(0.75), dark: NSColor.white.withAlphaComponent(0.15))

    public init() {}
    private static let standard = ChatTheme()
    // shortcut: one theme for the whole app; pass it through the environment when a host themes windows apart.
    public static var current: () -> ChatTheme = { standard }

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
}

enum Theme {
    static var ink: Color { ChatTheme.current().ink }
    static var inkSoft: Color { ChatTheme.current().inkSoft }
    static var accent: Color { ChatTheme.current().accent }
    static var background: Color { ChatTheme.current().background }
    static var paneStroke: Color { ChatTheme.current().paneStroke }
}

extension EnvironmentValues {
    @Entry var openChatFile: (String) -> Void = { _ in }
}
#endif
