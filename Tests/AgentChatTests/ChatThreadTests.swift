import XCTest
@testable import AgentChat

final class ChatThreadTests: XCTestCase {
    func testTokensLinesBelongToTheTurnOfTheLastUserItemAndReplaceEachOther() {
        var log = ChatLog()
        for line in [
            #"{"kind":"tokens","output":5}"#,
            #"{"kind":"assistant","id":"a0","text":"hello"}"#,
            #"{"kind":"user","id":"u1","text":"fix it"}"#,
            #"{"kind":"tokens","output":40,"input":900,"cache":12000,"model":"claude-opus-5-5"}"#,
            #"{"kind":"tool","id":"t1","tool":"Bash","input":"make"}"#,
            #"{"kind":"tokens","output":1412,"input":12400,"cache":186000,"model":"claude-opus-5-5"}"#,
            #"{"kind":"assistant","id":"a1","text":"Fixed."}"#,
            #"{"kind":"user","id":"u2","text":"thanks"}"#,
            #"{"kind":"assistant","id":"a2","text":"You're welcome."}"#,
            #"{"kind":"tokens","input":3}"#, // no output: not a count
        ] { log.add(Data(line.utf8)) }
        let turns = log.turns(live: false)
        XCTAssertEqual(turns.map(\.id), ["start", "u1", "u2"])
        XCTAssertEqual(turns[0].tokens, TurnTokens(output: 5))
        XCTAssertEqual(turns[1].tokens, TurnTokens(output: 1412, input: 12400, cache: 186000, model: "claude-opus-5-5"))
        XCTAssertNil(turns[2].tokens)
    }

    func testTokenLabelsAndTheirDetail() {
        XCTAssertEqual(TurnTokens(output: 86).label, "86 tokens")
        XCTAssertEqual(TurnTokens(output: 1).label, "1 token")
        XCTAssertEqual(TurnTokens(output: 1412).label, "1.4k tokens")
        XCTAssertEqual(TurnTokens(output: 2000).label, "2k tokens")
        XCTAssertEqual(TurnTokens(output: 12_400).label, "12k tokens")
        XCTAssertEqual(TurnTokens(output: 1_250_000).label, "1.2M tokens")
        XCTAssertEqual(TurnTokens(output: 1412, input: 12400, cache: 186000, model: "claude-opus-5-5").detail(took: "14s"),
                       "Output 1,412\nInput 12.4k · Cache 186k\nModel claude-opus-5-5 · 14s")
        XCTAssertEqual(TurnTokens(output: 9).detail(), "Output 9")
    }

    func testAReplyGoesAheadOfTheMessageAsAQuoteTheBubbleReadsBack() throws {
        let answer = "## Three places use `ChatView.width`\n\nand more after."
        XCTAssertEqual(ReplyQuote.snippet(answer), "Three places use ChatView.width")
        XCTAssertEqual(ReplyQuote.snippet("```swift\nlet x = 1\n```"), "let x = 1")
        XCTAssertEqual(ReplyQuote.snippet(String(repeating: "a", count: 200)).count, ReplyQuote.limit)
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour, parts.minute) = (2026, 12, 24, 15, 2)
        let at = Calendar.current.date(from: parts)
        let sent = ReplyQuote.message("Do it for Linux too", replyingTo: answer, at: at)
        XCTAssertEqual(sent, "> [Reply 15:02] Three places use ChatView.width\n\nDo it for Linux too")
        let back = try XCTUnwrap(ReplyQuote.parse(sent))
        XCTAssertEqual(back.time, "15:02")
        XCTAssertEqual(back.snippet, "Three places use ChatView.width")
        XCTAssertEqual(back.rest, "Do it for Linux too")
        XCTAssertNil(ReplyQuote.parse("> just a quote\n\ntext"))
        XCTAssertNil(ReplyQuote.parse("hi > [Reply 15:02] x"))
    }

    @MainActor func testReactionsAreKeptOnThisDeviceOnePerAnswer() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ChatThreadTests-\(UUID())"))
        let reactions = ChatReactions(defaults: defaults)
        reactions.toggle("👍", on: "a1")
        reactions.toggle("❤️", on: "a2")
        reactions.toggle("✓", on: "a2") // replaces the heart
        XCTAssertEqual(ChatReactions(defaults: defaults).all, ["a1": "👍", "a2": "✓"])
        reactions.toggle("👍", on: "a1") // off again
        XCTAssertNil(ChatReactions(defaults: defaults)["a1"])
    }

    func testRevealTimesFollowTheLinesWithinTheirLimits() {
        let s = RevealPlan.speed
        // Two lines: 440 ms × S; a long block stops at 900 ms × S; 260 ms × S between them.
        let two = RevealPlan.plan(lines: [2, 20])
        XCTAssertEqual(two[0].duration, 0.44 * s, accuracy: 1e-9)
        XCTAssertEqual(two[1].start, two[0].end + 0.26 * s, accuracy: 1e-9)
        XCTAssertEqual(two[1].duration, 0.9 * s, accuracy: 1e-9)
        // More than two waiting behind a block: at most 250 ms and no pause, until only two are left.
        let many = RevealPlan.plan(lines: [10, 10, 1, 10, 10])
        XCTAssertEqual(many[0].duration, 0.25, accuracy: 1e-9)
        XCTAssertEqual(many[1].start, many[0].end, accuracy: 1e-9)
        XCTAssertEqual(many[1].duration, 0.25, accuracy: 1e-9)
        XCTAssertEqual(many[2].start, many[1].end, accuracy: 1e-9)
        XCTAssertEqual(many[2].duration, 0.22 * s, accuracy: 1e-9) // two behind it: back to the normal pace
        XCTAssertEqual(many[3].start, many[2].end + 0.26 * s, accuracy: 1e-9)
        XCTAssertEqual(many[4].duration, 0.9 * s, accuracy: 1e-9)
        // Eased progress: nothing before its start, all after its end.
        XCTAssertEqual(RevealPlan.shown(at: 0, two), [0, 0])
        XCTAssertEqual(RevealPlan.shown(at: two[1].end + 1, two), [1, 1])
        XCTAssertEqual(RevealPlan.shown(at: two[0].duration / 2, two)[0], 0.75, accuracy: 1e-9)
    }

    func testANewAnswerIsUncoveredOnlyWhenSeenAndWanted() {
        let now = Date()
        let fresh = now.addingTimeInterval(-0.5)
        XCTAssertTrue(RevealPlan.animates(since: fresh, still: false, following: true, total: 2, now: now))
        XCTAssertFalse(RevealPlan.animates(since: nil, still: false, following: true, total: 2, now: now), "history shows whole")
        XCTAssertFalse(RevealPlan.animates(since: fresh, still: true, following: true, total: 2, now: now), "Reduce Motion")
        XCTAssertFalse(RevealPlan.animates(since: fresh, still: false, following: false, total: 2, now: now), "scrolled away or not on screen")
        XCTAssertFalse(RevealPlan.animates(since: now.addingTimeInterval(-3), still: false, following: true, total: 2, now: now), "over")
        // Timed from when it shows as the answer: its turn stopped being live after it came in.
        XCTAssertEqual(shownSince(fresh, now), now)
        XCTAssertEqual(shownSince(fresh, nil), fresh)
        XCTAssertNil(shownSince(nil, now), "history stays history")
    }

    func testBlocksMovedByPixelRoundingAreNotAChange() {
        let a = [0: CGRect(x: 22, y: 0, width: 660, height: 45), 1: CGRect(x: 22, y: 55, width: 660, height: 53)]
        XCTAssertTrue(RevealFrames.same(a, a.mapValues { $0.offsetBy(dx: 0, dy: 0.2) }), "a fraction of a point would replan every frame")
        XCTAssertFalse(RevealFrames.same(a, a.mapValues { $0.offsetBy(dx: 0, dy: 3) }))
        XCTAssertFalse(RevealFrames.same(a, [0: a[0]!]))
    }

    #if os(macOS)
    @MainActor func testAHiddenWindowStopsFollowingSoARunningRevealShowsWhole() {
        let c = ChatList.Coordinator(), following = ChatFollowing(), scroll = ChatList.ChatScrollView()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = scroll
        (c.scroll, c.rowEnvironment.following) = (scroll, following)
        c.occlusion(Notification(name: NSWindow.didChangeOcclusionStateNotification, object: NSWindow()))
        XCTAssertTrue(following.on, "another window's change leaves the chat alone")
        c.occlusion(Notification(name: NSWindow.didChangeOcclusionStateNotification, object: window))
        XCTAssertFalse(following.on, "a window that isn't on screen isn't followed")
    }
    #endif
}
