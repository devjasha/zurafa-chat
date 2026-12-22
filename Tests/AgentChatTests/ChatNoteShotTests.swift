#if os(macOS)
@testable import AgentChat
import SwiftUI
import WebKit
import XCTest

/// Off-screen shots of note cards with fake data, when ZURAFA_SHOTS names a folder. ZURAFA_SHOT_PHOTOS: a folder of
/// NAME.jpg pictures; ZURAFA_APP_DIR: Zurafa's apps/windows, for the web shots' look.
final class ChatNoteShotTests: XCTestCase {
    /// A fake screenshot in the temp folder, as a paste is saved; and one the Mac has since deleted.
    static let shot = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-paste-shot-demo.png").path
    static let gone = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-paste-0-gone.png").path
    /// A transparent PNG (a logo on nothing): it shows on the bubble, not on black.
    static let clear = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-paste-shot-clear.png").path

    static var lines: [String] { [
        #"{"kind":"user","id":"u1","text":"Is the approval card fix through review?","at":"2026-12-17T14:05:00Z"}"#,
        #"{"kind":"assistant","id":"a1","text":"Reshiram is on the second fix; Victini rechecks it next.","at":"2026-12-17T14:05:40Z"}"#,
        #"{"kind":"user","id":"u2","text":"<zurafa from=\"captain reshiram\">P8 fix 2 is in: 0d9ba01 on rs-approval-chat, not pushed. The keyboard now belongs to one specific prompt; if it changes, the card lets go and focus returns to the message box.</zurafa>\n<zurafa from=\"t6 zur: reshiram\">finished its turn: The second chat card fix is in…; see zurafa read t6</zurafa>\n<zurafa from=\"captain victini@studio\">Recheck of 0d9ba01: OK. The chat card's keyboard is now tied to one prompt on both the Mac and the web.</zurafa>\n<zurafa from=\"t45 fix-paste\">48 tests pass</zurafa>\n<zurafa from=\"t7 zur: reshiram\">is blocked (permission); see zurafa read t7</zurafa>\n<zurafa from=\"t9 zur: latias\">hit an error: xcodebuild failed (exit 65); see zurafa read t9</zurafa>","at":"2026-12-17T14:09:00Z"}"#,
        #"{"kind":"assistant","id":"a2","text":"Both are done: the fix is in and Victini says OK. Want me to merge it?","at":"2026-12-17T14:09:20Z"}"#,
        #"{"kind":"user","id":"u3","text":"@\#(shot) Ich würde gerne das Design der Agenten Nachrichten bearbeiten.","at":"2026-12-17T14:10:00Z"}"#,
        #"{"kind":"user","id":"u4","text":"@\#(gone)\nUnd das hier von letzter Woche","at":"2026-12-17T14:11:00Z"}"#,
        #"{"kind":"user","id":"u5","text":"@\#(clear)\nDas Logo, freigestellt","at":"2026-12-17T14:12:00Z"}"#,
    ] }

    /// Draws the fake screenshot: a dark window with a bar and an orange-framed card.
    static func writeShot() throws {
        let image = NSImage(size: NSSize(width: 600, height: 400), flipped: true) { r in
            NSColor(srgbRed: 0.13, green: 0.16, blue: 0.24, alpha: 1).setFill(); r.fill()
            NSColor(white: 1, alpha: 0.18).setFill(); NSBezierPath(roundedRect: NSRect(x: 40, y: 36, width: 520, height: 44), xRadius: 12, yRadius: 12).fill()
            let card = NSBezierPath(roundedRect: NSRect(x: 40, y: 120, width: 400, height: 150), xRadius: 20, yRadius: 20)
            NSColor(srgbRed: 0.95, green: 0.52, blue: 0.23, alpha: 0.18).setFill(); card.fill()
            NSColor(srgbRed: 0.95, green: 0.52, blue: 0.23, alpha: 1).setStroke(); card.lineWidth = 4; card.stroke()
            return true
        }
        let rep = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: shot))
        try? FileManager.default.removeItem(atPath: gone)
        let logo = NSImage(size: NSSize(width: 400, height: 280), flipped: true) { _ in
            NSColor(srgbRed: 0.95, green: 0.52, blue: 0.23, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 60, y: 40, width: 200, height: 200)).fill()
            NSColor(srgbRed: 0.27, green: 0.65, blue: 0.35, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 180, y: 90, width: 170, height: 120), xRadius: 24, yRadius: 24).fill()
            return true
        }
        let clearRep = try XCTUnwrap(logo.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        XCTAssertTrue(clearRep.hasAlpha)
        try XCTUnwrap(clearRep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: clear))
    }

    static func zurs() -> [ChatZur] {
        let photos = ProcessInfo.processInfo.environment["ZURAFA_SHOT_PHOTOS"]
        return [("reshiram", "fox", "orange", nil), ("victini", "cat", "red", "studio"), ("victini", "owl", "teal", nil), ("latias", "slime", "green", nil)].map { name, avatar, color, host in
            var z = ChatZur(name: name, avatar: avatar, color: color)
            z.host = host
            z.photo = photos.flatMap { NSImage(contentsOfFile: "\($0)/\(name).jpg") }
            return z
        }
    }

    @MainActor func testShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        try Self.writeShot()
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
            .environment(\.chatOpenPane) { _ in }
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
        try Self.writeShot()
        let shotData = try Data(contentsOf: URL(fileURLWithPath: Self.shot)).base64EncodedString()
        let clearData = try Data(contentsOf: URL(fileURLWithPath: Self.clear)).base64EncodedString()
        let env = ProcessInfo.processInfo.environment
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../web").standardizedFileURL
        let app = env["ZURAFA_APP_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let css = app.map { "<link rel=\"stylesheet\" href=\"\($0.appendingPathComponent("style.css").absoluteString)\">" } ?? ""
        let look = app.map { "<script>window.zurafa = { chrome() {}, copy() {} };</script><script src=\"\($0.appendingPathComponent("model.js").absoluteString)\"></script><script src=\"\($0.appendingPathComponent("look.js").absoluteString)\"></script>" } ?? ""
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
        const zur = { reshiram: '#f2853a', victini: '#e5484d', latias: '#46a758' };
        // As the Windows host's pasteThumb: the daemon's ui.paste_thumb, which fails for a paste the Mac deleted.
        const pasteThumb = async (p) => { if (p.includes('gone')) throw new Error('gone'); return { data: p.includes('clear') ? '\(clearData)' : '\(shotData)', mime: 'image/png' }; };
        // As the Windows host's noteZur gives one: the pixel avatar on a 12×12 canvas, freestanding (here a stand-in).
        function noteZur(from) {
          const z = zur[from.replace(/@.*/, '')];
          if (!z) return null;
          const px = document.createElement('canvas'), g = px.getContext('2d');
          px.width = px.height = 12;
          g.fillStyle = 'rgba(0,0,0,.6)'; g.fillRect(2, 1, 8, 10); g.fillStyle = z; g.fillRect(3, 2, 6, 8); g.fillStyle = '#f5f5f5'; g.fillRect(4, 4, 2, 2); g.fillRect(7, 4, 2, 2); g.fillStyle = '#1f1f29'; g.fillRect(4, 5, 1, 1); g.fillRect(7, 5, 1, 1);
          return { face: px, color: z };
        }
        function render(scheme) {
          if (typeof Look !== 'undefined') { Look.get = (k, f) => (k === 'appearance' ? scheme : f); Look.apply(); }
          document.documentElement.dataset.scheme = scheme;
          document.body.style.background = 'var(--bg, ' + (scheme === 'dark' ? '#1f1f1f' : '#fafafa') + ')';
          const self = { open: new Map(), host: { noteZur, pasteThumb, openPane() {} }, meta: { agentName: 'giratina' }, toggle() {}, shots: ZurafaChat.Chat.prototype.shots };
          const box = document.getElementById('box');
          box.replaceChildren(...ChatModel.turns(\(items)).map((t) => {
            const turn = document.createElement('div');
            turn.className = 'turn';
            turn.append(...t.notes.map((n, i) => ZurafaChat.Chat.prototype.user.call(self, n, 'n' + i, t.user?.at)));
            if (t.answer) { const a = document.createElement('div'); a.className = 'answer'; a.textContent = t.answer.text; turn.append(a); }
            return turn;
          }));
          // Thumbnails come back from the host a moment later.
          return new Promise((done) => setTimeout(() => { const r = box.getBoundingClientRect(); done([Math.ceil(r.width), Math.ceil(r.height)]); }, 300));
        }
        </script></body></html>
        """.write(to: page, atomically: true, encoding: .utf8)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 1400))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        let until = Date().addingTimeInterval(10)
        while view.isLoading, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        for scheme in ["light", "dark"] {
            var size: [Any]?, image: NSImage?, failure: Error?
            view.callAsyncJavaScript("return await render(scheme)", arguments: ["scheme": scheme], in: nil, in: .page) { r in
                switch r { case .success(let v): size = v as? [Any]; case .failure(let e): failure = e }
            }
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
