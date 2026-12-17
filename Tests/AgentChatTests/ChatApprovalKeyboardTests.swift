#if os(macOS)
@testable import AgentChat
import SwiftUI
import XCTest

/// The real ChatView in a window, keys sent as AppKit events: the message box never answers a permission prompt.
@MainActor final class ChatApprovalKeyboardTests: XCTestCase {
    func testTheEmptyMessageBoxTakesEveryKeyAsText() throws {
        var answers: [String] = [], allowed: [Bool] = []
        let host = ChatHost(send: { _ in }, press: { _ in }, answerPermission: { allowed.append($0) }, showTerminal: {}, open: { _ in },
                            answerOption: { key, _ in answers.append(key) })
        let agent = ChatAgent(id: "claude", name: "Claude", dir: "/tmp", state: .blocked, message: "Push the branch", asksPermission: true,
                              permission: ChatPermission(prompt: "a1", title: "Run a command", detail: "git push",
                                                         options: ["Yes", "Yes, and don’t ask again for git push", "No"]))
        let view = NSHostingView(rootView: ChatView(agent: agent, focused: true, host: host, feed: ChatFeed()).frame(width: 700, height: 600))
        let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 700, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        let spin = { (s: Double) in RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        spin(0.5)
        // The message box: focused: true gives it the keyboard, as in the app.
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView, "the message box has the keyboard")
        XCTAssertEqual(editor.string, "")
        func key(_ chars: String, code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
                if type == .keyDown, flags.contains(.command), window.performKeyEquivalent(with: e) { continue }
                window.sendEvent(e)
            }
            spin(0.15)
        }
        key("2", code: 19)
        XCTAssertEqual(editor.string, "2", "the first key of a message is text")
        editor.string = ""
        key("1", code: 18)
        key("\u{1b}", code: 53)
        key("\r", code: 36, .command)
        XCTAssertEqual(answers, [], "nothing answered from the message box")
        XCTAssertEqual(allowed, [])
        XCTAssertTrue(editor.string.hasPrefix("1"), "'1' went into the box: \(editor.string.debugDescription)")

        // ⇧⌘Y takes the keyboard to the card; there, 2 answers, and the keyboard goes back to the message box.
        key("y", code: 16, [.command, .shift])
        XCTAssertFalse(window.firstResponder is NSTextView, "the card has the keyboard")
        key("2", code: 19)
        XCTAssertEqual(answers, ["2"])
        spin(0.3)
        XCTAssertTrue(window.firstResponder is NSTextView, "back in the message box")
    }
}
#endif

#if os(macOS)
import WebKit

/// web/chat.js's real Chat in a WebKit DOM: the message box never answers; Ctrl+Shift+Y gives the card the keyboard.
@MainActor final class WebChatApprovalKeyboardTests: XCTestCase {
    func testTheEmptyMessageBoxNeverAnswers() throws {
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../web").standardizedFileURL
        let page = FileManager.default.temporaryDirectory.appendingPathComponent("zurafa-chat-keys.html")
        try """
        <!doctype html><html><body>
        <script src="\(web.appendingPathComponent("chat-model.js").absoluteString)"></script>
        <script src="\(web.appendingPathComponent("chat.js").absoluteString)"></script>
        <script>
        const span = () => document.createElement('span');
        ZurafaChat.setup({ icon: span, glyph: span, spinner: span, tool: () => document.createElement('button') });
        async function run() {
          const answers = [], log = [];
          const meta = { agent: 'claude', program: 'claude', agentName: 'Claude', state: 'blocked', path: '/tmp', permission: true,
            record: { prompt: 'a1', title: 'Run a command', detail: 'git push', msg: 'Push it', options: ['Yes', 'Yes, and don’t ask again', 'No'] } };
          const chat = new ZurafaChat.Chat({ meta: () => meta, read: async () => ({ lines: [], next: 0 }), type: async () => null, press() {},
            answerPermission: (ok) => answers.push(ok), showTerminal() {}, answerOption: (key) => answers.push(key) }, 'k');
          document.body.append(chat.box);
          await new Promise((r) => setTimeout(r, 100));
          const text = chat.input.text;
          const key = (key, x = {}) => { const e = new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true, ...x }); document.activeElement.dispatchEvent(e); return e.defaultPrevented; };
          const where = () => (document.activeElement === text ? 'box' : document.activeElement?.classList.contains('approve') ? 'card' : document.activeElement?.tagName);
          text.focus();
          chat.drawAsk();                                                       // a new card while the box has the keyboard
          log.push(where());
          // 1, 2 and Esc stay the box's keys; Ctrl/Cmd+Enter is the box's send (empty: nothing), never an answer.
          log.push([key('1'), key('2'), key('Escape')]); key('Enter', { ctrlKey: true }); key('Enter', { metaKey: true }); log.push(answers.length);
          chat.drawAsk(); log.push(where());                                    // a status update
          log.push(key('y', { ctrlKey: true, shiftKey: true }), where());       // Ctrl+Shift+Y
          chat.drawAsk(); log.push(where());                                    // a redraw keeps it on the card
          key('2'); log.push(where());                                          // answers, back to the box
          chat.drawAsk(); log.push(where());
          key('2');                                                             // the box again: text
          chat.close();
          return JSON.stringify({ log, answers });
        }
        </script></body></html>
        """.write(to: page, atomically: true, encoding: .utf8)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.loadFileURL(page, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        let until = Date().addingTimeInterval(10)
        while view.isLoading, Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        var result: Any?, failure: Error?
        view.callAsyncJavaScript("return await run()", arguments: [:], in: nil, in: .page) { r in
            switch r { case let .success(v): result = v; case let .failure(e): failure = e }
        }
        while result == nil, failure == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        if let failure { throw failure }
        let out = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(result as? String).utf8)) as? [String: Any])
        let log = try XCTUnwrap(out["log"] as? [Any])
        XCTAssertEqual(log[0] as? String, "box", "a new card leaves the keyboard in the box")
        XCTAssertEqual(log[1] as? [Bool], [false, false, false], "1, 2 and Esc stay the box's keys: \(out)")
        XCTAssertEqual(log[2] as? Int, 0, "nothing answered from the box, Ctrl/Cmd+Enter included")
        XCTAssertEqual(log[3] as? String, "box", "a redraw leaves it in the box")
        XCTAssertEqual(log[4] as? Bool, true)
        XCTAssertEqual(log[5] as? String, "card", "Ctrl+Shift+Y")
        XCTAssertEqual(log[6] as? String, "card")
        XCTAssertEqual(log[7] as? String, "box", "after an answer")
        XCTAssertEqual(log[8] as? String, "box")
        XCTAssertEqual(out["answers"] as? [String], ["2"], "only the armed card's 2: \(out)")
    }
}
#endif
