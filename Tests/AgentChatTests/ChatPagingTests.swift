#if os(macOS)
import XCTest
@testable import AgentChat

@MainActor final class ChatPagingTests: XCTestCase {
    /// A feed with older lines left, as Zurafa's PaneFeed: each read lays the chat out again with one more turn in front.
    final class Paged: ChatFeed {
        var lines = [#"{"kind":"user","id":"u3","text":"hi"}"#], older = ["u1", "u2"], reads = 0
        override var hasEarlier: Bool { !older.isEmpty }
        override func earlier() async {
            reads += 1
            guard let id = older.popLast() else { return }
            lines.insert(#"{"kind":"user","id":"\#(id)","text":"hi"}"#, at: 0)
            var log = ChatLog()
            log.add(lines.map { Data($0.utf8) })
            self.log = log
        }
    }

    func testEarlierShowsLoadedTurnsBeforeReadingOlderOnes() async {
        let feed = Paged()
        feed.publish(feed.lines)
        // More turns loaded than shown: no read.
        let more = await ChatView.earlier(shown: 30, of: 40, feed: feed)
        XCTAssertEqual([more, feed.reads], [60, 0])
        // All shown: the feed reads older lines in front.
        let next = await ChatView.earlier(shown: 30, of: 1, feed: feed)
        XCTAssertEqual([next, feed.reads], [60, 1])
        XCTAssertEqual(feed.log.items.map(\.id), ["u2", "u3"])
        XCTAssertTrue(feed.hasEarlier)
    }

    func testAFeedThatDoesNotPageHasNoEarlier() async {
        let feed = ChatFeed()
        XCTAssertFalse(feed.hasEarlier)
        await feed.earlier()
    }
}
#endif
