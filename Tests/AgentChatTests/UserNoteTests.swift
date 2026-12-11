import XCTest
@testable import AgentChat

/// The same strings as web/test.js 'user notes'.
final class UserNoteTests: XCTestCase {
    private func pasted(_ inner: String) -> String { "\n\n<pasted_content id=\"5d38\">\n\(inner)\n</pasted_content id=\"5d38\">" }
    private func zurafa(_ from: String, _ body: String) -> String { "<zurafa from=\"\(from)\">\(body)</zurafa>" }
    private func note(_ from: String, _ text: String) -> UserNote { UserNote(kind: .note, from: from, text: text) }
    private func user(_ text: String, _ images: [String] = []) -> UserNote { UserNote(kind: .user, text: text, images: images) }

    func testNoteSenders() {
        XCTAssertEqual(userNotes(pasted(zurafa("captain giratina", "Reviewed it.\nTwo steps were out of order."))),
                       [note("giratina", "Reviewed it.\nTwo steps were out of order.")])
        XCTAssertEqual(userNotes(pasted(zurafa("t30 zur: ampharos", "finished its turn"))), [note("ampharos", "finished its turn")])
        XCTAssertEqual(userNotes(pasted(zurafa("t45 fix-paste", "48 tests pass"))), [note("fix-paste", "48 tests pass")])
    }

    func testNoteWithoutWrapper() {
        XCTAssertEqual(userNotes(zurafa("captain reshiram", "Done.") + "\n"), [note("reshiram", "Done.")])
    }

    func testSeveralNotes() {
        let two = [note("fix-paste", "tests pass"), note("giratina", "ship it")]
        XCTAssertEqual(userNotes(pasted(zurafa("t45 fix-paste", "tests pass")) + pasted(zurafa("captain giratina", "ship it"))), two, "back to back")
        XCTAssertEqual(userNotes(pasted(zurafa("t45 fix-paste", "tests pass") + zurafa("captain giratina", "ship it"))), two, "in one paste")
        XCTAssertEqual(userNotes("look at this\n" + pasted(zurafa("t45 fix-paste", "tests pass")) + "\nand this"),
                       [user("look at this"), note("fix-paste", "tests pass"), user("and this")], "with typed text")
    }

    func testPlainMessage() {
        XCTAssertEqual(userNotes("  fix the <b>login</b>\n"), [user("fix the <b>login</b>")])
        XCTAssertEqual(userNotes(pasted("long paste")), [user("long paste")])
        XCTAssertEqual(userNotes("why does `<zurafa from=\"x\">` show?"), [user("why does `<zurafa from=\"x\">` show?")], "not a whole element")
        XCTAssertEqual(userNotes(" \n"), [])
    }

    func testPastePathLine() {
        let path = "/var/folders/tk/31t/T/zurafa-paste-74149891-44FD.png"
        XCTAssertEqual(userNotes("@\(path)\nThe dashboard doesn't look good."), [user("The dashboard doesn't look good.", [path])])
        XCTAssertEqual(userNotes("see @/tmp/zurafa-paste-1.txt"), [user("see @/tmp/zurafa-paste-1.txt")], "not a screenshot")
    }

    func testCompaction() {
        let text = "This session is being continued from a previous conversation that ran out of context. Summary: <zurafa from=\"x\">a</zurafa>"
        XCTAssertEqual(userNotes("\n" + text), [UserNote(kind: .summary, text: text)])
    }

    func testTurnCarriesThem() {
        var log = ChatLog()
        log.add(Data(#"{"kind":"user","id":"1","text":"<zurafa from=\"t45 fix-paste\">hi</zurafa>"}"#.utf8))
        XCTAssertEqual(log.turns(live: false).first?.notes.map(\.kind), [.note])
    }
}
