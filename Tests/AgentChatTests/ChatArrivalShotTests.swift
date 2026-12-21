#if os(macOS)
@testable import AgentChat
import SwiftUI
import WebKit
import XCTest

/// Off-screen shots of a reply arriving, with fake data, when ZURAFA_SHOTS names a folder: the typing bubble while the
/// agent works, while it waits on the user (none), and the answer in its place. ZURAFA_APP_DIR: Zurafa's apps/windows,
/// for the web shots' look. The web ones run the real `Chat` against a fake host and also fail on a script error.
final class ChatArrivalShotTests: XCTestCase {
    /// A turn that started 42 s ago.
    static let start = Date().addingTimeInterval(-42)
    static func at(_ s: Double) -> String { start.addingTimeInterval(s).formatted(.iso8601) }
    /// Earlier turns, so the chat scrolls.
    static let history = (0..<6).flatMap { n in
        [#"{"kind":"user","id":"h\#(n)","text":"Earlier question \#(n + 1)","at":"\#(at(-600 + Double(n) * 60))"}"#,
         #"{"kind":"assistant","id":"r\#(n)","text":"An earlier answer, a few lines long so the chat fills up.\nIt goes on for a second line,\nand a third.","at":"\#(at(-590 + Double(n) * 60))"}"#]
    }
    static let work = [
        #"{"kind":"user","id":"u1","text":"Can you run the four live checks now?","at":"\#(at(0))"}"#,
        #"{"kind":"tool","id":"t1","tool":"Bash","input":"zurafa-orch captain list","at":"\#(at(2))"}"#,
        #"{"kind":"result","for":"t1","text":"ok","ok":true,"at":"\#(at(3))"}"#,
        #"{"kind":"assistant","id":"a1","text":"Checking the Windows attach next.","at":"\#(at(10))"}"#,
        #"{"kind":"tool","id":"t2","tool":"Read","input":"/Users/me/reports/2026-12-17-release.md","at":"\#(at(12))"}"#,
        #"{"kind":"result","for":"t2","text":"ok","ok":true,"at":"\#(at(40))"}"#,
    ]
    static let answer = #"{"kind":"assistant","id":"a2","text":"Done. All four checks passed:\n\n- Attach on Windows copies to the Mac and the agent reads it.\n- The preview opens in the Windows pane.\n- Tables render with aligned columns.\n- Notifications say \"giratina finished\".\n\nNext I would tag 0.1.67 once you have tried it yourself.","at":"\#(at(42))"}"#

    @MainActor func testMacShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        var working = ChatLog(), answered = ChatLog()
        working.add(Self.work.map { Data($0.utf8) })
        answered.add((Self.work + [Self.answer]).map { Data($0.utf8) })
        let states: [(String, ChatLog, ChatAgent.State, Bool)] = [
            ("1-working", working, .working, true), ("2-done-answer-not-read", working, .idle, true),
            ("3-answered", answered, .idle, false), ("4-blocked", working, .blocked, true),
        ]
        for scheme in [ColorScheme.light, .dark] {
            for (name, log, state, live) in states {
                let agent = ChatAgent(id: "claude", name: "giratina", dir: nil, state: state, message: state == .blocked ? "Run a command?" : nil)
                let view = VStack(alignment: .leading) { TurnView(turn: log.turns(live: live)[0], agent: agent, live: live, last: true) }
                    .frame(width: 520).padding(16)
                    .background(scheme == .dark ? Color(white: 0.12) : Color(white: 0.98))
                    .environment(\.colorScheme, scheme)
                try shot(view, scheme: scheme, to: URL(fileURLWithPath: dir).appendingPathComponent("mac-\(name)-\(scheme == .dark ? "dark" : "light").png"))
            }
        }
    }

    @MainActor private func shot(_ view: some View, scheme: ColorScheme, to url: URL) throws {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }

    /// The web chat through a reply: working, done with the answer not read yet, then frames of the answer growing out
    /// of the typing bubble; and a chat scrolled up, where the answer only brings the "New answer" pill.
    @MainActor func testWebShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../web").standardizedFileURL
        let app = ProcessInfo.processInfo.environment["ZURAFA_APP_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let css = app.map { "<link rel=\"stylesheet\" href=\"\($0.appendingPathComponent("style.css").absoluteString)\">" } ?? ""
        let look = app.map { "<script>window.zurafa = { chrome() {}, copy() {} };</script><script src=\"\($0.appendingPathComponent("model.js").absoluteString)\"></script><script src=\"\($0.appendingPathComponent("look.js").absoluteString)\"></script>" } ?? ""
        let json = { (l: [String]) in String(data: try! JSONSerialization.data(withJSONObject: l), encoding: .utf8)! }
        let page = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-chat-arrival-shot.html")
        try """
        <!doctype html><html><head><meta charset="utf-8">\(css)<link rel="stylesheet" href="\(web.appendingPathComponent("chat.css").absoluteString)">
        <style>body { margin: 0; font: 13px -apple-system, sans-serif; } #frame { position: relative; width: 560px; height: 600px; overflow: hidden; }
        :root { --ink: #1d1d1f; --soft: #6e6e73; --i3: #00000008; --i6: #0000000f; --i10: #0000001a; --i50: #00000080; --accent: #d97757; --mono: ui-monospace, monospace; }
        :root[data-scheme=dark] { --ink: #f2f2f7; --soft: #a1a1a8; --i3: #ffffff08; --i6: #ffffff0f; --i10: #ffffff1f; --i50: #ffffff80; color: var(--ink); }</style></head>
        <body><div id="frame"></div>\(look)
        <script src="\(web.appendingPathComponent("chat-model.js").absoluteString)"></script>
        <script src="\(web.appendingPathComponent("chat.js").absoluteString)"></script>
        <script>
        window.errors = [];
        window.onerror = (m) => { errors.push(String(m)); };
        const span = (t) => { const s = document.createElement('span'); s.textContent = t || ''; return s; };
        ZurafaChat.setup({ icon: (n) => span(n === 'spark' ? '✻' : ''), glyph: () => span('◆'), spinner: () => span('…'), tool: () => span('⧉'), pop() {}, popRow: () => span() });
        const work = \(json(Self.work)), history = \(json(Self.history)), answer = \(json([Self.answer])), lines = [];
        const meta = { agent: 'claude', agentName: 'giratina', state: 'working', path: '/Users/me/zurafa', record: {} };
        let chat;
        function start(scheme, long) {
          if (typeof Look !== 'undefined') { Look.get = (k, f) => (k === 'appearance' ? scheme : f); Look.apply(); }
          document.documentElement.dataset.scheme = scheme;
          document.body.style.background = 'var(--bg, ' + (scheme === 'dark' ? '#1f1f1f' : '#fafafa') + ')';
          chat?.close();
          lines.splice(0, lines.length, ...(long ? history : []), ...work);
          meta.state = 'working';
          chat = new ZurafaChat.Chat({ meta: () => meta, read: async (from) => ({ lines: lines.slice(from), next: lines.length }), type: async () => null,
            press() {}, showTerminal() {}, change: async () => {}, answerPermission() {} }, 'k');
          document.getElementById('frame').replaceChildren(chat.box);
          chat.update();
          return errors.join('\\n');
        }
        function done() { meta.state = 'idle'; chat.update(); return errors.join('\\n'); }
        function reply() { lines.push(...answer); chat.read(); return errors.join('\\n'); }
        function blocked() { meta.state = 'blocked'; meta.record = { msg: 'Run a command?' }; chat.update(); return errors.join('\\n'); }
        function scrolledUp() { chat.log.scrollTop = 0; chat.log.dispatchEvent(new Event('scroll')); return errors.join('\\n'); }
        // The page's animations at `ms` in, or finished: an off-screen window's clock stands still, so the frames are sought.
        function seek(ms) { for (const a of document.getAnimations()) { try { if (ms < 0) a.finish(); else { a.pause(); a.currentTime = ms; } } catch {} } return errors.join('\\n'); }
        // Once done: the answer's height is its own again (none set) and the folded work is gone.
        function settled() { const a = chat.col.querySelector('.answer:not(.typing)'); return [a.style.height, a.getAnimations().length, chat.col.querySelectorAll('.turn:last-child > .work').length].join(); }
        function shown() { return [!chat.col.querySelector('.answer.typing'), !!chat.col.querySelector('.answer:not(.typing)'), chat.pill.hidden].join(); }
        </script></body></html>
        """.write(to: page, atomically: true, encoding: .utf8)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 560, height: 600))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        let until = Date().addingTimeInterval(10)
        while view.isLoading, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

        func js(_ code: String) throws -> String {
            var out: Any?, failure: Error?, finished = false
            view.evaluateJavaScript(code) { r, e in out = r; failure = e; finished = true }
            while !finished { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            if let failure { throw failure }
            return out as? String ?? ""
        }
        func step(_ code: String) throws { let errors = try js(code); XCTAssertEqual(errors, "", code) }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func snap(_ name: String) throws {
            var image: NSImage?, failure: Error?
            view.takeSnapshot(with: WKSnapshotConfiguration()) { i, e in image = i; failure = e }
            while image == nil, failure == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            if let failure { throw failure }
            let rep = try XCTUnwrap(image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("web-\(name).png"))
        }
        for scheme in ["light", "dark"] {
            try step("start('\(scheme)')"); wait(0.6)
            XCTAssertEqual(try js("shown()"), "false,false,true") // the typing bubble, no answer
            try snap("1-working-\(scheme)")
            try step("done()"); wait(0.3)
            XCTAssertEqual(try js("shown()"), "false,false,true") // done, answer not read: the bubble holds its place
            try snap("2-done-answer-not-read-\(scheme)")
            try step("reply()"); wait(0.2)
            for ms in [0, 80, 160] { try step("seek(\(ms))"); wait(0.15); try snap("3-answer-\(ms)ms-\(scheme)") }
            try step("seek(-1)"); wait(1.2) // a hidden page's timers run late
            try snap("3-answer-end-\(scheme)")
            XCTAssertEqual(try js("shown()"), "true,true,true") // the answer in the bubble's place, at the bottom: no pill
            XCTAssertEqual(try js("settled()"), ",0,0")
            try step("start('\(scheme)')"); wait(0.6)
            try step("blocked()"); wait(0.2)
            XCTAssertEqual(try js("shown()"), "true,false,true") // waiting on the user: no typing bubble
            try snap("4-blocked-\(scheme)")
        }
        // Scrolled up when the answer comes: nothing moves, the pill shows.
        try step("start('light', true)"); wait(0.6)
        try step("scrolledUp()"); try step("done()"); try step("reply()"); wait(0.4)
        XCTAssertEqual(try js("shown()"), "true,true,false")
        try snap("5-scrolled-up-pill-light")
        // 2 s after a stop without an answer, the turn lets go by itself.
        try step("start('light')"); wait(0.6)
        try step("done()"); wait(2.3)
        XCTAssertEqual(try js("shown()"), "true,false,true")
    }
}
#endif
