#if os(macOS)
@testable import AgentChat
import SwiftUI
import XCTest

/// Off-screen shots of the chat layout (B3 thread, A1 reveal) with fake data, when ZURAFA_SHOTS names a folder: the whole
/// chat in a 1280 pt window, light and dark, and an answer half uncovered.
final class ChatLayoutShotTests: XCTestCase {
    static let start = Date().addingTimeInterval(-300)
    static func at(_ s: Double) -> String { start.addingTimeInterval(s).formatted(.iso8601) }
    static let lines = [
        #"{"kind":"user","id":"u1","text":"Is the fade fix in yet?","at":"\#(at(0))"}"#,
        #"{"kind":"tokens","output":86,"input":2100,"cache":41000,"model":"claude-opus-5-5"}"#,
        #"{"kind":"assistant","id":"a1","text":"Yes, it's merged. Build 63 is running on your Mac.","at":"\#(at(4))"}"#,
        #"{"kind":"user","id":"u2","text":"Where is the width limited today?","at":"\#(at(30))"}"#,
        #"{"kind":"tool","id":"t1","tool":"Grep","input":"ChatView.width","at":"\#(at(32))"}"#,
        #"{"kind":"result","for":"t1","text":"3 matches","ok":true,"at":"\#(at(34))"}"#,
        #"{"kind":"tokens","output":1412,"input":12400,"cache":186000,"model":"claude-opus-5-5"}"#,
        #"{"kind":"assistant","id":"a2","text":"Three places use `ChatView.width` and with it the same 880 px column for history and composer:\n\n- `ChatView.swift:59` – header and notes\n- `ChatList.swift:176` – the history\n- `ChatView.swift:95` – composer and footer\n\nThe web does the same in `chat.css`. Proposal: two values instead of one.","at":"\#(at(82))"}"#,
        #"{"kind":"user","id":"u3","text":"> [Reply 15:04] Three places use ChatView.width and with it the same 880 px column for history and composer:\n\nCheck Reshiram's branch with the new widths, please.","at":"\#(at(120))"}"#,
        #"{"kind":"tool","id":"t2","tool":"Bash","input":"git log --oneline -3 origin/chat-layout","at":"\#(at(124))"}"#,
        #"{"kind":"result","for":"t2","text":"ok","ok":true,"at":"\#(at(126))"}"#,
        #"{"kind":"tokens","output":2930,"input":18800,"cache":204000,"model":"claude-opus-5-5"}"#,
    ]
    static let long = #"{"kind":"assistant","id":"a3","text":"I checked Reshiram's branch. The widths are separate now, and the reading measure only applies to running text – code and tables use the whole column. Two small things caught my eye, both quick to fix.\n\n```swift\npublic static let logWidth: CGFloat = 1120\npublic static let composerWidth: CGFloat = 760\npublic static let measure: CGFloat = 660   // running text\n```\n\n| Check | Mac | Windows | Linux |\n|---|---|---|---|\n| Widths separate | ✓ | ✓ | ✓ |\n| Measure 660 | ✓ | ✓ | – |\n| Narrow window | ✓ | ✓ | ✓ |\n\n1. Linux doesn't take `measure` yet – it's missing in `chat.css`.\n2. Below 900 px the composer jumps by 4 px.\n\nShall I give Reshiram the two fixes?","at":"\#(at(200))"}"#

    @MainActor func testChatLayoutShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        let out = URL(fileURLWithPath: dir)
        let host = ChatHost(send: { _ in }, press: { _ in }, answerPermission: { _ in }, showTerminal: {}, open: { _ in })
        let reactions = ChatReactions.shared
        let liked = reactions["a2"] == "👍"
        if !liked { reactions.toggle("👍", on: "a2") }
        defer { if !liked { reactions.toggle("👍", on: "a2") } }
        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .dark ? "dark" : "light"
            // Done: three answers, a quote in the last question, a reply started in the composer.
            let feed = ChatFeed()
            feed.publish(Self.lines + [Self.long])
            let reply = feed.log.items.first { $0.id == "a3" }
            try shot(ChatView(agent: ChatAgent(id: "claude", name: "giratina", dir: "/Users/me/Projects/zurafa-chat", state: .idle), focused: false,
                              host: host, feed: feed, replyTo: reply), scheme: scheme, to: out.appendingPathComponent("mac-\(name).png"))
            // Working: the dot breathes where the answer will be; then waiting on the user (hollow yellow).
            let live = ChatFeed()
            live.publish(Self.lines)
            try shot(ChatView(agent: ChatAgent(id: "claude", name: "giratina", dir: "/Users/me/Projects/zurafa-chat", state: .working), focused: false,
                              host: host, feed: live), scheme: scheme, to: out.appendingPathComponent("mac-\(name)-working.png"), size: NSSize(width: 1280, height: 560))
            try shot(ChatView(agent: ChatAgent(id: "claude", name: "giratina", dir: "/Users/me/Projects/zurafa-chat", state: .blocked, message: "Run a command?"), focused: false,
                              host: host, feed: live), scheme: scheme, to: out.appendingPathComponent("mac-\(name)-waiting.png"), size: NSSize(width: 1280, height: 560))
        }
        // Mid-reveal: the long answer came in a moment ago, the line and dot at its uncovered edge.
        for (ms, scheme) in [(1500, ColorScheme.light), (3200, .dark)] {
            let feed = ChatFeed()
            feed.publish(Self.lines)
            let view = ChatView(agent: ChatAgent(id: "claude", name: "giratina", dir: "/Users/me/Projects/zurafa-chat", state: .idle), focused: false, host: host, feed: feed)
            try shot(view, scheme: scheme, to: out.appendingPathComponent("mac-reveal-\(ms)ms-\(scheme == .dark ? "dark" : "light").png"), wait: Double(ms) / 1000) {
                feed.publish([Self.long]) // arrives now, into a chat already shown
            }
        }
    }

    @MainActor private func shot(_ view: some View, scheme: ColorScheme, to url: URL, size: NSSize = NSSize(width: 1280, height: 860),
                                 wait: Double = 0.6, then: (() -> Void)? = nil) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
            .background(scheme == .dark ? Color(white: 0.11) : Color(white: 0.99)).environment(\.colorScheme, scheme))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        if let then {
            then()
            RunLoop.main.run(until: Date().addingTimeInterval(wait))
        }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }
}
#endif
