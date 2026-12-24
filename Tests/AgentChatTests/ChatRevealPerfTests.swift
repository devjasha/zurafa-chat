#if os(macOS)
@testable import AgentChat
import SwiftUI
import XCTest

/// Frame times while a long answer is uncovered, in the real chat (ChatView in its AppKit table) in an off-screen window:
/// each 1/60 s the run loop's overrun plus a forced layout and draw. Only when ZURAFA_PERF names a report file.
final class ChatRevealPerfTests: XCTestCase {
    @MainActor func testLongAnswerRevealFrameTimes() throws {
        guard let path = ProcessInfo.processInfo.environment["ZURAFA_PERF"] else { throw XCTSkip("set ZURAFA_PERF to measure") }
        let para = "The reveal masks a block that is laid out once; only the uncovered part takes room, so the table measures the row again each frame while it grows. "
        var md: [String] = []
        for i in 1...12 {
            md += ["\(para)\(para)", "- point \(i).a with `code`\n- point \(i).b\n- point \(i).c",
                   "```swift\nlet a\(i) = 1\nlet b\(i) = a\(i) + 2\nfunc f\(i)() -> Int { a\(i) * b\(i) }\n```",
                   "| Check | Mac | Win |\n|---|---|---|\n| one | ✓ | ✓ |\n| two | ✓ | – |"]
        }
        let text = md.joined(separator: "\n\n").replacingOccurrences(of: "\n", with: "\\n")
        let feed = ChatFeed()
        feed.publish(ChatLayoutShotTests.lines)
        let host = ChatHost(send: { _ in }, press: { _ in }, answerPermission: { _ in }, showTerminal: {}, open: { _ in })
        let size = NSSize(width: 1280, height: 860)
        let view = NSHostingView(rootView: ChatView(agent: ChatAgent(id: "claude", name: "giratina", dir: "/tmp", state: .idle), focused: false, host: host, feed: feed)
            .frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let table = try XCTUnwrap(Self.find(NSTableView.self, in: view))
        feed.publish([#"{"kind":"assistant","id":"long","text":"\#(text)","at":"\#(Date().formatted(.iso8601))"}"#.replacingOccurrences(of: ProcessInfo.processInfo.environment["ZURAFA_PERF_HISTORY"] == nil ? "\u{0}" : #","at":"#, with: #","x":"#)])
        var frames: [(ms: Double, height: CGFloat)] = []
        let frame = 1.0 / 60
        var next = Date().addingTimeInterval(frame)
        let end = Date().addingTimeInterval(16)
        while Date() < end {
            RunLoop.main.run(until: next)
            let late = Date().timeIntervalSince(next)
            let t = Date()
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let work = max(0, late) + Date().timeIntervalSince(t)
            frames.append((work * 1000, table.numberOfRows > 0 ? table.rect(ofRow: table.numberOfRows - 1).height : 0))
            next = max(next.addingTimeInterval(frame), Date())
        }
        let growing = frames.indices.dropFirst().filter { frames[$0].height != frames[$0 - 1].height }
        let ms = growing.map { frames[$0].ms }.sorted()
        func p(_ q: Double) -> Double { ms.isEmpty ? 0 : ms[min(ms.count - 1, Int(Double(ms.count) * q))] }
        let first = frames.first { $0.height > 0 }?.height ?? 0, last = frames.last?.height ?? 0
        let report = String(format: """
            Long answer: %d blocks, %d chars. 16 s at 60 Hz, %d frames; the last row grew in %d of them (%.0f → %.0f pt).
            Frame work while growing (run-loop overrun + forced layout/draw), ms: p50 %.1f, p95 %.1f, p99 %.1f, max %.1f; over 16.7: %d, over 33: %d.
            """, md.count, text.count, frames.count, growing.count, first, last, p(0.5), p(0.95), p(0.99), ms.last ?? 0,
            ms.filter { $0 > 16.7 }.count, ms.filter { $0 > 33 }.count)
        let trace = frames.map { String(format: "%.0f@%.0f", $0.ms, $0.height) }.joined(separator: " ")
        try (report + "\n" + trace).write(toFile: path, atomically: true, encoding: .utf8)
        print(report)
        XCTAssertGreaterThan(growing.count, 100, "the answer grows frame by frame")
        XCTAssertLessThan(p(0.95), 33, "growing frames stay smooth")
    }

    @MainActor static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let v = view as? T { return v }
        for s in view.subviews { if let v = find(type, in: s) { return v } }
        return nil
    }
}
#endif
