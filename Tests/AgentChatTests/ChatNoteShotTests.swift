#if os(macOS)
@testable import AgentChat
import SwiftUI
import WebKit
import XCTest

/// Off-screen shots of note cards with fake data, when ZURAFA_SHOTS names a folder. ZURAFA_SHOT_PHOTOS: a folder of
/// NAME.jpg pictures; ZURAFA_APP_DIR: Zurafa's apps/windows, for the web shots' look.
final class ChatNoteShotTests: XCTestCase {
    static let lines = [
        #"{"kind":"user","id":"u1","text":"Is the approval card fix through review?","at":"2026-12-17T14:05:00Z"}"#,
        #"{"kind":"assistant","id":"a1","text":"Reshiram is on the second fix; Victini rechecks it next.","at":"2026-12-17T14:05:40Z"}"#,
        #"{"kind":"user","id":"u2","text":"<zurafa from=\"captain reshiram\">P8 fix 2 is in: 0d9ba01 on rs-approval-chat, not pushed. The keyboard now belongs to one specific prompt; if it changes, the card lets go and focus returns to the message box.</zurafa>\n<zurafa from=\"t6 zur: reshiram\">finished its turn: The second chat card fix is in…</zurafa>\n<zurafa from=\"captain victini@studio\">Recheck of 0d9ba01: OK. The chat card's keyboard is now tied to one prompt on both the Mac and the web.</zurafa>\n<zurafa from=\"t45 fix-paste\">48 tests pass</zurafa>","at":"2026-12-17T14:09:00Z"}"#,
        #"{"kind":"assistant","id":"a2","text":"Both are done: the fix is in and Victini says OK. Want me to merge it?","at":"2026-12-17T14:09:20Z"}"#,
    ]

    static func zurs() -> [ChatZur] {
        let photos = ProcessInfo.processInfo.environment["ZURAFA_SHOT_PHOTOS"]
        return [("reshiram", "fox", "orange", nil), ("victini", "cat", "red", "studio"), ("victini", "owl", "teal", nil)].map { name, avatar, color, host in
            var z = ChatZur(name: name, avatar: avatar, color: color)
            z.host = host
            z.photo = photos.flatMap { NSImage(contentsOfFile: "\($0)/\(name).jpg") }
            return z
        }
    }

    @MainActor func testShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        var log = ChatLog()
        log.add(Self.lines.map { Data($0.utf8) })
        let turns = log.turns(live: false)
        let agent = ChatAgent(id: "claude", name: "giratina", dir: nil, state: .idle)
        for scheme in [ColorScheme.light, .dark] {
            let view = VStack(alignment: .leading, spacing: 14) {
                ForEach(turns) { TurnView(turn: $0, agent: agent, live: false, last: false) }
            }
            .frame(width: 430).padding(16)
            .background(scheme == .dark ? Color(white: 0.12) : Color(white: 0.98))
            .environment(\.colorScheme, scheme)
            .environment(\.chatFaces, Self.zurs())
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
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("mac-note-cards-\(scheme == .dark ? "dark" : "light").png"))
        }
    }

    @MainActor func testWebShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        let env = ProcessInfo.processInfo.environment
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../web").standardizedFileURL
        let app = env["ZURAFA_APP_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let css = app.map { "<link rel=\"stylesheet\" href=\"\($0.appendingPathComponent("style.css").absoluteString)\">" } ?? ""
        let look = app.map { "<script>window.zurafa = { chrome() {}, copy() {} };</script><script src=\"\($0.appendingPathComponent("model.js").absoluteString)\"></script><script src=\"\($0.appendingPathComponent("look.js").absoluteString)\"></script>" } ?? ""
        let photo = { (n: String) in env["ZURAFA_SHOT_PHOTOS"].map { URL(fileURLWithPath: "\($0)/\(n).jpg").absoluteString } ?? "" }
        let page = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-chat-note-shot.html")
        let items = String(data: try JSONSerialization.data(withJSONObject: Self.lines.map { try JSONSerialization.jsonObject(with: Data($0.utf8)) }), encoding: .utf8)!
        try """
        <!doctype html><html><head><meta charset="utf-8">\(css)<link rel="stylesheet" href="\(web.appendingPathComponent("chat.css").absoluteString)">
        <style>* { animation: none !important; } body { margin: 0; } #box { width: 430px; padding: 16px; display: grid; gap: 14px; }</style></head>
        <body><div id="box"></div>\(look)
        <script src="\(web.appendingPathComponent("chat-model.js").absoluteString)"></script>
        <script src="\(web.appendingPathComponent("chat.js").absoluteString)"></script>
        <script>
        ZurafaChat.setup({ icon: () => document.createElement('span'), glyph: () => document.createElement('span') });
        // As the Windows host's zurFace draws one: the picture, round, with a pixel avatar (here a stand-in) at its corner.
        const zur = { reshiram: ['\(photo("reshiram"))', '#f2853a'], victini: ['\(photo("victini"))', '#e5484d'] };
        function noteZur(from) {
          const z = zur[from.replace(/@.*/, '')];
          if (!z) return null;
          const wrap = document.createElement('span'), img = document.createElement('img'), px = document.createElement('canvas');
          wrap.className = 'zurface'; img.className = 'face'; img.src = z[0]; img.style.width = img.style.height = '24px';
          px.className = 'pixel corner'; px.width = px.height = 12; px.style.width = px.style.height = '10px';
          const g = px.getContext('2d'); g.fillStyle = z[1]; g.fillRect(2, 2, 8, 9); g.fillStyle = '#1f1f29'; g.fillRect(4, 5, 1, 1); g.fillRect(7, 5, 1, 1);
          wrap.append(img, px);
          return { face: wrap, color: z[1] };
        }
        function render(scheme) {
          if (typeof Look !== 'undefined') { Look.get = (k, f) => (k === 'appearance' ? scheme : f); Look.apply(); }
          document.documentElement.dataset.scheme = scheme;
          document.body.style.background = 'var(--bg, ' + (scheme === 'dark' ? '#1f1f1f' : '#fafafa') + ')';
          const self = { open: new Map(), host: { noteZur }, meta: { agentName: 'giratina' }, toggle() {} };
          const box = document.getElementById('box');
          box.replaceChildren(...ChatModel.turns(\(items)).map((t) => {
            const turn = document.createElement('div');
            turn.className = 'turn';
            turn.append(...t.notes.map((n, i) => ZurafaChat.Chat.prototype.user.call(self, n, 'n' + i, t.user?.at)));
            if (t.answer) { const a = document.createElement('div'); a.className = 'answer'; a.textContent = t.answer.text; turn.append(a); }
            return turn;
          }));
          const r = box.getBoundingClientRect();
          return [Math.ceil(r.width), Math.ceil(r.height)];
        }
        </script></body></html>
        """.write(to: page, atomically: true, encoding: .utf8)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 900))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        let until = Date().addingTimeInterval(10)
        while view.isLoading, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        for scheme in ["light", "dark"] {
            var size: [Any]?, image: NSImage?, failure: Error?
            view.evaluateJavaScript("render('\(scheme)')") { r, e in size = r as? [Any]; failure = e }
            while size == nil, failure == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            if let failure { throw failure }
            let config = WKSnapshotConfiguration()
            config.rect = NSRect(x: 0, y: 0, width: size![0] as! Double, height: size![1] as! Double)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            view.takeSnapshot(with: config) { i, e in image = i; failure = e }
            while image == nil, failure == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            if let failure { throw failure }
            let rep = try XCTUnwrap(image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("windows-note-cards-\(scheme).png"))
        }
    }
}
#endif
