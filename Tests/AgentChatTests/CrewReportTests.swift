import XCTest
@testable import AgentChat

/// Variant C and the repeat rule (Fix 2): the same cases as web/test.js 'crew reports'.
final class CrewReportTests: XCTestCase {
    private func zurafa(_ from: String, _ body: String) -> String { "<zurafa from=\"\(from)\">\(body)</zurafa>" }
    private func turns(_ lines: [[String: Any]], live: Bool = false) -> [ChatTurn] {
        var log = ChatLog()
        log.add(lines.map { try! JSONSerialization.data(withJSONObject: $0) })
        return log.turns(live: live)
    }
    private func user(_ id: String, _ text: String, _ at: String) -> [String: Any] { ["kind": "user", "id": id, "text": text, "at": at] }
    private func answer(_ id: String, _ text: String, _ at: String) -> [String: Any] { ["kind": "assistant", "id": id, "text": text, "at": at] }
    private let report = "Dictation redesign started: t32 on dictation-redesign."

    func testAReportOpensTheLeadsFoldAsItsFirstStep() {
        let t = turns([user("u1", zurafa("captain reshiram", report), "2026-12-23T15:00:00.000Z"),
                       ["kind": "tool", "id": "c1", "tool": "Read", "input": "x", "at": "2026-12-23T15:00:01.000Z"],
                       answer("a1", "Reshiram started the dictation.", "2026-12-23T15:00:02.000Z")])
        XCTAssertEqual(t.count, 1)
        XCTAssertEqual(t[0].reports.map(\.from), ["reshiram"])
        XCTAssertEqual(t[0].steps.map(\.note?.text), [report, nil])
        XCTAssertEqual(t[0].steps[0].id, "u1#0")
        let title = t[0].foldTitle("giratina")
        XCTAssertEqual([title.head, title.from, title.tail], ["giratina · Report from", "reshiram", " · 2s"])
        XCTAssertNil(t[0].joinedLabel)
    }

    func testFinishedWithTheSameReportJoinsTheRoundBeforeAsACheckmark() {
        let t = turns([user("u1", zurafa("captain reshiram", report), "2026-12-23T15:00:00.000Z"),
                       answer("a1", "Started.", "2026-12-23T15:00:02.000Z"),
                       // zurafa-orch cuts the finished words at 400 with …; the start of the report is enough.
                       user("u2", zurafa("t33 zur: reshiram", "finished its turn: Dictation redesign started: t32…; see zurafa read t33"), "2026-12-23T15:01:00.000Z"),
                       answer("a2", "Nothing new.", "2026-12-23T15:01:03.000Z")])
        XCTAssertEqual(t.count, 1, "one round")
        XCTAssertEqual(t[0].answer?.text, "Started.", "the round's answer stays")
        XCTAssertEqual(t[0].joinedLabel, "+1 report")
        XCTAssertEqual(t[0].steps.map(\.repeats), [false, true, false], "report, ✓ repeat, the joined answer")
        XCTAssertEqual(t[0].steps.last?.items[0].text, "Nothing new.", "nothing is lost: the joined answer is a step")
    }

    func testTheSameWordsAgainAndAnEmptyFinishAreRepeats() {
        let t = turns([user("u1", zurafa("captain reshiram", report), "2026-12-23T15:00:00.000Z"),
                       answer("a1", "Started.", "2026-12-23T15:00:02.000Z"),
                       user("u2", zurafa("captain reshiram", "Dictation  redesign\nstarted: t32 on dictation-redesign.") + zurafa("t33 zur: reshiram", "finished its turn; see zurafa read t33"), "2026-12-23T15:05:00.000Z"),
                       answer("a2", "Nothing new.", "2026-12-23T15:05:03.000Z")])
        XCTAssertEqual(t.count, 1)
        XCTAssertEqual(t[0].joined, 1)
        XCTAssertEqual(t[0].repeats, ["u2#0", "u2#1"])
    }

    func testNewWordsAnotherSenderOrMoreThanTenMinutesAreNoRepeat() {
        for (later, at) in [(zurafa("t33 zur: reshiram", "finished its turn: Dictation merged, 40 tests pass."), "2026-12-23T15:01:00.000Z"),
                            (zurafa("captain victini", report), "2026-12-23T15:01:00.000Z"),
                            (zurafa("captain reshiram", report), "2026-12-23T15:10:01.000Z")] {
            let t = turns([user("u1", zurafa("captain reshiram", report), "2026-12-23T15:00:00.000Z"), answer("a1", "Started.", "2026-12-23T15:00:02.000Z"),
                           user("u2", later, at), answer("a2", "Merged.", "2026-12-23T15:10:03.000Z")])
            XCTAssertEqual(t.count, 2, later)
            XCTAssertEqual(t[1].repeats, [], later)
        }
    }

    func testTypedWordsBlockedAndErrorNotesNeverJoinOrRepeat() {
        let blocked = zurafa("t33 zur: reshiram", "is blocked (permission); see zurafa read t33")
        let t = turns([user("u1", zurafa("captain reshiram", report), "2026-12-23T15:00:00.000Z"), answer("a1", "Started.", "2026-12-23T15:00:02.000Z"),
                       user("u2", zurafa("captain reshiram", report) + "\nwhat about this?", "2026-12-23T15:01:00.000Z"), answer("a2", "This.", "2026-12-23T15:01:02.000Z"),
                       user("u3", blocked, "2026-12-23T15:02:00.000Z"), answer("a3", "Approve it.", "2026-12-23T15:02:02.000Z"),
                       user("u4", blocked, "2026-12-23T15:03:00.000Z"), answer("a4", "Still.", "2026-12-23T15:03:02.000Z")])
        XCTAssertEqual(t.count, 4, "the user's own words open a round; a blocked note is never a repeat")
        XCTAssertEqual(t[1].repeats, ["u2#0"], "the repeat in it is still a checkmark")
        XCTAssertEqual(t[2].reports, [], "blocked stays a line of its own, with Review")
        XCTAssertEqual(t[2].foldTitle("giratina").head, "giratina worked for 2s")
    }

    func testARoundOfRepeatsWithALongAnswerKeepsItsRow() {
        let long = String(repeating: "The lead says more than an acknowledgement here. ", count: 5)
        let t = turns([user("u1", zurafa("captain reshiram", report), "2026-12-23T15:00:00.000Z"), answer("a1", "Started.", "2026-12-23T15:00:02.000Z"),
                       user("u2", zurafa("captain reshiram", report), "2026-12-23T15:01:00.000Z"), answer("a2", long, "2026-12-23T15:01:03.000Z")])
        XCTAssertEqual(t.count, 2, "a long answer is news of its own")
        XCTAssertEqual(t[1].repeats, ["u2#0"], "the note in it is still a checkmark")
        XCTAssertEqual(t[0].joined, 0)
    }
}
