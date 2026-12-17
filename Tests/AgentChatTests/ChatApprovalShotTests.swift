#if os(macOS)
@testable import AgentChat
import SwiftUI
import WebKit
import XCTest

/// Off-screen shots of the chat's approval card with fake data, when ZURAFA_SHOTS names a folder. The web card
/// uses the app's look from ZURAFA_APP_DIR (Zurafa's apps/windows: style.css, model.js, look.js).
final class ChatApprovalShotTests: XCTestCase {
    static let claude = ChatPermission(prompt: "a1", title: "Run a command", detail: "git push origin rs-approval-ui",
                                       options: ["Yes", "Yes, and don’t ask again for git push commands in /Users/me/Projects/Zurafa", "No, and tell Claude what to do differently (esc)"])
    static let auto = ChatPermission(prompt: "b2", title: "Edit notes.txt", detail: "/Users/me/Projects/site/notes.txt",
                                     options: ["Yes", "Yes, allow all edits during this session (shift+tab)", "Yes, and switch to auto mode", "No"])
    static let codex = ChatPermission(prompt: "c3", title: "Run a command", detail: "pnpm test --filter billing -- --reporter=dot\n  && pnpm lint",
                                      options: ["Yes, proceed (y)", "Yes, and don't ask again for commands that start with `pnpm test` (p)", "No, and tell Codex what to do differently (esc)"],
                                      warnings: [2: "Adds this rule to your global Codex rules (~/.codex/rules), for every project."])

    @MainActor func testShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        var armed = ChatPress()
        _ = armed.press(3, labels: Self.auto.options)
        let shots: [(String, ChatPermission, String?, ColorScheme, ChatPress)] = [
            ("mac-chat-claude-light", Self.claude, "Push the branch for review", .light, ChatPress()),
            ("mac-chat-auto-mode-armed-dark", Self.auto, nil, .dark, armed),
            ("mac-chat-codex-always-warning", Self.codex, "Run the billing tests", .light, ChatPress()),
            ("mac-chat-waiting-for-menu", ChatPermission(prompt: "d4", title: "Fetch a page", detail: "https://example.com/docs"), nil, .dark, ChatPress()),
        ]
        for (name, p, msg, scheme, press) in shots {
            let view = VStack(spacing: 0) {
                ChatApprovalCard(permission: p, message: msg, answer: { _ in }, showTerminal: {}, press: .constant(press))
                RoundedRectangle(cornerRadius: 14).strokeBorder(.gray.opacity(0.3)).frame(height: 76)
                    .overlay(alignment: .topLeading) { Text("Ask, build, / for commands, @ for references…").foregroundStyle(.secondary).padding(14) }
            }
            .frame(width: 560).padding(16)
            .background(scheme == .dark ? Color(white: 0.12) : Color(white: 0.98))
            .environment(\.colorScheme, scheme)
            let host = NSHostingView(rootView: view)
            host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            let size = host.fittingSize
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.frame = NSRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    @MainActor func testWebShots() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZURAFA_SHOTS"] else { throw XCTSkip("set ZURAFA_SHOTS to render") }
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../web").standardizedFileURL
        let app = ProcessInfo.processInfo.environment["ZURAFA_APP_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let css = app.map { "<link rel=\"stylesheet\" href=\"\($0.appendingPathComponent("style.css").absoluteString)\">" } ?? ""
        let look = app.map { "<script>window.zurafa = { chrome() {}, copy() {} };</script><script src=\"\($0.appendingPathComponent("model.js").absoluteString)\"></script><script src=\"\($0.appendingPathComponent("look.js").absoluteString)\"></script>" } ?? ""
        let page = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-chat-card-shot.html")
        try """
        <!doctype html><html><head><meta charset="utf-8">\(css)<link rel="stylesheet" href="\(web.appendingPathComponent("chat.css").absoluteString)">
        <style>* { animation: none !important; } body { margin: 0; } #box { width: 560px; padding: 16px; }</style></head>
        <body><div id="box"></div>\(look)
        <script src="\(web.appendingPathComponent("chat-model.js").absoluteString)"></script>
        <script src="\(web.appendingPathComponent("chat.js").absoluteString)"></script>
        <script>
        ZurafaChat.setup({ icon: () => document.createElement('span') });
        function render(scheme, p, armed, warn) {
          if (typeof Look !== 'undefined') { Look.get = (k, f) => (k === 'appearance' ? scheme : f); Look.apply(); }
          document.body.style.background = 'var(--bg, ' + (scheme === 'dark' ? '#1f1f1f' : '#fafafa') + ')';
          const self = { armed, host: { showTerminal() {}, optionWarning: (n) => (n === 2 ? warn : undefined) }, press() {} };
          const box = document.getElementById('box');
          box.replaceChildren(ZurafaChat.Chat.prototype.approvalCard.call(self, p), ZurafaChat.composer(async () => true).form);
          const r = box.getBoundingClientRect();
          return [Math.ceil(r.width), Math.ceil(r.height)];
        }
        </script></body></html>
        """.write(to: page, atomically: true, encoding: .utf8)
        func js(_ p: ChatPermission, msg: String? = nil) -> [String: Any] {
            ["prompt": p.prompt, "title": p.title ?? "", "detail": p.detail ?? "", "msg": msg ?? "", "options": p.options]
        }
        let shots: [(String, String, [String: Any], [String: Any]?, String?)] = [
            ("web-chat-claude-dark", "dark", js(Self.claude, msg: "Push the branch for review"), nil, nil),
            ("web-chat-auto-mode-armed-light", "light", js(Self.auto), ["n": 3, "until": 9e15], nil),
            ("web-chat-codex-always-warning-dark", "dark", js(Self.codex, msg: "Run the billing tests"), nil, Self.codex.warnings[2]),
        ]
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 900))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        let until = Date().addingTimeInterval(10)
        while view.isLoading, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        for (name, scheme, p, armed, warn) in shots {
            let args = String(data: try JSONSerialization.data(withJSONObject: [scheme, p, armed ?? NSNull(), warn ?? NSNull()]), encoding: .utf8)!
            var size: [Any]?, image: NSImage?, failure: Error?
            view.evaluateJavaScript("render(...\(args))") { r, e in size = r as? [Any]; failure = e }
            while size == nil, failure == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            if let failure { throw failure }
            let config = WKSnapshotConfiguration()
            config.rect = NSRect(x: 0, y: 0, width: size![0] as! Double, height: size![1] as! Double)
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            view.takeSnapshot(with: config) { i, e in image = i; failure = e }
            while image == nil, failure == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            if let failure { throw failure }
            let rep = try XCTUnwrap(image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
#endif
