#if os(macOS)
@testable import AgentChat
import SwiftUI
import WebKit
import XCTest

/// The Mac chat stays at its last message: when it opens (a tab or Zur switch builds a new `ChatList`), when a tall
/// message arrives, and while the chat moves by itself; only the reader scrolling up unpins it.
/// With ZURAFA_SHOTS, also a shot of each end state.
@MainActor final class ChatScrollTests: XCTestCase {
    static let agent = ChatAgent(id: "claude", name: "giratina", dir: nil, state: .idle, message: nil)
    static func line(_ s: String) -> Data { Data(s.utf8) }
    static func turn(_ n: Int, lines: Int = 3) -> [Data] {
        let text = (1...lines).map { "Line \($0) of answer \(n), long enough to wrap once in a narrow chat column like this one." }.joined(separator: "\\n")
        return [line(#"{"kind":"user","id":"u\#(n)","text":"Question \#(n)"}"#), line(#"{"kind":"assistant","id":"a\#(n)","text":"\#(text)"}"#)]
    }

    final class Box { var pinned = true }
    let box = Box()
    var host: NSHostingView<AnyView>!
    var window: NSWindow!
    let feed = ChatFeed()

    func view(_ log: ChatLog) -> AnyView {
        let turns = log.turns(live: false)
        return AnyView(ChatList(turns: turns.enumerated().map { i, t in TurnView(turn: t, agent: Self.agent, live: false, last: i == turns.count - 1) },
                                earlier: nil, feed: feed, open: { _ in }, pinned: Binding(get: { [box] in box.pinned }, set: { [box] in box.pinned = $0 }))
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.98)).environment(\.colorScheme, .light))
    }

    /// Shows `log` in a 560 x 520 window. `late`: the chat first lays out at no size, as a tab being built does.
    func show(_ log: ChatLog, late: Bool = false) {
        host = NSHostingView(rootView: view(log))
        host.appearance = NSAppearance(named: .aqua)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: late ? 0 : 560, height: late ? 0 : 520), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        if late {
            wait(0.1)
            window.setContentSize(NSSize(width: 560, height: 520))
        }
        wait(0.8)
    }

    func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func find(_ v: NSView) -> NSScrollView? { v as? NSScrollView ?? v.subviews.lazy.compactMap(find).first }
    var scroll: NSScrollView { find(host)! }
    var table: NSTableView { scroll.documentView as! NSTableView }
    /// How far the chat's end is below the visible bottom: 0 at the bottom.
    var below: CGFloat { table.frame.height + scroll.contentInsets.bottom - scroll.contentView.bounds.maxY }

    func shot(_ name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { return }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("mac-\(name).png"))
    }

    func history(_ n: Int = 12) -> ChatLog {
        var log = ChatLog()
        log.add((0..<n).flatMap { Self.turn($0) })
        return log
    }

    func testOpensAtTheLastMessage() throws {
        show(history())
        XCTAssertGreaterThan(table.frame.height, 1000, "the chat scrolls")
        XCTAssertEqual(below, 0, accuracy: 1, "opens at its last message")
        try shot("open")
    }

    func testOpensAtTheLastMessageWhenItGetsItsSizeLate() throws {
        show(history(), late: true)
        XCTAssertEqual(below, 0, accuracy: 1, "opens at its last message")
        try shot("open-late")
    }

    func testOpensAgainAtTheLastMessage() throws {
        let log = history()
        show(log)
        show(log) // the same feed, its heights known: a switch back
        XCTAssertEqual(below, 0, accuracy: 1)
    }

    func testANarrowerChatStaysAtItsLastMessage() throws {
        show(history())
        window.setContentSize(NSSize(width: 380, height: 520)) // a split, or the chat first laid out at a passing width
        wait(0.5)
        XCTAssertEqual(below, 0, accuracy: 1, "rewrapped rows grew the chat under it")
        try shot("narrower")
    }

    func testATallAnswerArrivesWholeInView() throws {
        var log = history()
        show(log)
        log.add(Self.turn(99, lines: 30))
        host.rootView = view(log)
        wait(1.2)
        XCTAssertTrue(box.pinned)
        XCTAssertEqual(below, 0, accuracy: 1, "the new answer's end is in view")
        try shot("tall-answer")
    }

    func testTheChatMovingByItselfKeepsItPinned() throws {
        show(history())
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: clip.bounds.origin.y - 120)) // a layout pass or an interrupted glide
        scroll.reflectScrolledClipView(clip)
        wait(0.1)
        XCTAssertTrue(box.pinned, "nobody scrolled")
    }

    func testTheWheelUpUnpinsAndDownPinsAgain() throws {
        show(history())
        try wheel(400)
        XCTAssertGreaterThan(below, 100, "scrolled up")
        XCTAssertFalse(box.pinned, "scrolled up to read")
        try wheel(-2000)
        XCTAssertTrue(box.pinned, "back at the bottom")
    }

    func testAReaderScrolledUpStaysWhereTheyAre() throws {
        var log = history()
        show(log)
        try wheel(400)
        let top = scroll.contentView.bounds.origin.y
        log.add(Self.turn(99, lines: 30))
        host.rootView = view(log)
        wait(1.2)
        XCTAssertFalse(box.pinned)
        XCTAssertEqual(scroll.contentView.bounds.origin.y, top, accuracy: 1, "nothing moved under the reader")
    }

    /// The web chat (Windows, Linux) follows what grows after a draw (a picture loading, the composer growing) while it was
    /// at the bottom, never once the reader scrolled up; and a chat shown again opens at its last message.
    func testWebStaysAtItsLastMessage() throws {
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../web").standardizedFileURL
        let history = (0..<12).flatMap { n in
            [#"{"kind":"user","id":"u\#(n)","text":"Question \#(n)"}"#, #"{"kind":"assistant","id":"a\#(n)","text":"Answer \#(n),\nover a few lines,\nso the chat scrolls."}"#]
        }
        let json = String(data: try JSONSerialization.data(withJSONObject: history), encoding: .utf8)!
        let page = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-chat-scroll.html")
        try """
        <!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="\(web.appendingPathComponent("chat.css").absoluteString)">
        <style>body { margin: 0; font: 13px -apple-system, sans-serif; } #frame { position: relative; width: 560px; height: 500px; overflow: hidden; }</style></head>
        <body><div id="frame"></div>
        <script src="\(web.appendingPathComponent("chat-model.js").absoluteString)"></script>
        <script src="\(web.appendingPathComponent("chat.js").absoluteString)"></script>
        <script>
        window.errors = [];
        window.onerror = (m) => { errors.push(String(m)); };
        const span = (t) => { const s = document.createElement('span'); s.textContent = t || ''; return s; };
        ZurafaChat.setup({ icon: (n) => span(''), glyph: () => span(''), spinner: () => span(''), tool: () => span(''), pop() {}, popRow: () => span() });
        const lines = \(json), meta = { agent: 'claude', agentName: 'giratina', state: 'idle', path: '/Users/me', record: {} };
        const chat = new ZurafaChat.Chat({ meta: () => meta, read: async (from) => ({ lines: lines.slice(from), next: lines.length }), type: async () => null,
          press() {}, showTerminal() {}, change: async () => {}, answerPermission() {} }, 'k');
        document.getElementById('frame').append(chat.box);
        const below = () => String(Math.round(chat.log.scrollHeight - chat.log.scrollTop - chat.log.clientHeight));
        // A picture in the last answer loads: the chat grows with no draw.
        function grow() { const d = document.createElement('div'); d.style.height = '300px'; chat.col.lastElementChild.append(d); }
        function up() { chat.log.scrollTop = 0; chat.log.dispatchEvent(new Event('scroll')); }
        // Taken out of the page (another chat shown), an answer comes in, and back.
        function away() { chat.box.remove(); lines.push('{"kind":"user","id":"u99","text":"More?"}', '{"kind":"assistant","id":"a99","text":"Yes,\\nseveral\\nlines\\nmore\\nof\\nit."}'); chat.read(); }
        function back() { document.getElementById('frame').append(chat.box); }
        </script></body></html>
        """.write(to: page, atomically: true, encoding: .utf8)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 560, height: 500))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        let until = Date().addingTimeInterval(10)
        while view.isLoading, Date() < until { wait(0.05) }
        func js(_ code: String, then: String = "below()") throws -> String {
            var out: Any?, failure: Error?, finished = false
            view.evaluateJavaScript(code + "; errors.join('\\n') || " + then) { r, e in out = r; failure = e; finished = true }
            while !finished { wait(0.01) }
            if let failure { throw failure }
            return out as? String ?? ""
        }
        wait(0.5)
        XCTAssertEqual(try js("0"), "0", "opens at its last message")
        _ = try js("grow()"); wait(0.2)
        XCTAssertEqual(try js("0"), "0", "follows a picture that loaded")
        _ = try js("away()"); wait(0.3)
        _ = try js("back()"); wait(0.2)
        XCTAssertEqual(try js("0"), "0", "shown again at its last message")
        _ = try js("up()"); wait(0.1)
        _ = try js("grow()"); wait(0.2)
        XCTAssertEqual(try js("0", then: "String(chat.log.scrollTop)"), "0", "a reader scrolled up stays where they are")
    }

    /// A mouse wheel turned `dy` points (up when positive), as a discrete wheel sends it: no live scroll around it.
    func wheel(_ dy: Int32) throws {
        let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0))
        scroll.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: cg)))
        wait(0.1)
    }
}
#endif
