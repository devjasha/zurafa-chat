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

    func testPasteTokensLeadingTheText() {
        let path = "/var/folders/tk/31t/T/zurafa-paste-74149891-44FD.png", two = "/var/folders/tk/31t/T/zurafa-paste-1797929543616962000.png"
        let win = #"C:\Users\me\AppData\Local\Temp\zurafa-paste-2-shot.jpg"#
        XCTAssertEqual(userNotes("@\(path) @\(two) Ich würde gerne das Design bearbeiten.\nZweite Zeile"),
                       [user("Ich würde gerne das Design bearbeiten.\nZweite Zeile", [path, two])], "the iPhone's older form")
        XCTAssertEqual(userNotes("@\(win) look"), [user("look", [win])])
        XCTAssertEqual(userNotes("@\(path)"), [user("", [path])])
        XCTAssertEqual(userNotes("look @\(path)"), [user("look @\(path)")], "only leading tokens")
        XCTAssertEqual(userNotes("@src/zurafa-paste-1.png fix it"), [user("@src/zurafa-paste-1.png fix it")], "an absolute path only")
        XCTAssertEqual(userNotes("@\(path)x.txt hi"), [user("@\(path)x.txt hi")], "a png or jpeg only")
    }

    /// The same strings as web/test.js 'status notes'.
    func testStatusNotes() {
        XCTAssertEqual(noteStatus("finished its turn; see zurafa read t7"), NoteStatus(kind: .finished, verb: "finished its turn", pane: "t7"))
        XCTAssertEqual(noteStatus("finished its turn: I closed the Mac gap; see zurafa read t39"),
                       NoteStatus(kind: .finished, verb: "finished its turn", detail: "I closed the Mac gap", pane: "t39"))
        XCTAssertEqual(noteStatus("finished its turn"), NoteStatus(kind: .finished, verb: "finished its turn"))
        XCTAssertEqual(noteStatus("is blocked (permission); see zurafa read t2"), NoteStatus(kind: .blocked, verb: "needs approval", pane: "t2"))
        XCTAssertEqual(noteStatus("is blocked (question); see zurafa read t2"), NoteStatus(kind: .blocked, verb: "is waiting for you", pane: "t2"))
        XCTAssertEqual(noteStatus("is waiting on a dialog on its device"), NoteStatus(kind: .blocked, verb: "is waiting on a dialog"))
        XCTAssertEqual(noteStatus("hit an error: disk full; see zurafa read t3"), NoteStatus(kind: .error, verb: "hit an error", detail: "disk full", pane: "t3"))
        XCTAssertEqual(noteStatus("exited (exit 3); see zurafa read t2"), NoteStatus(kind: .exited, verb: "exited (exit 3)", pane: "t2"))
        for words in ["Verdict: OK once 3 musts are fixed.", "finished its turnaround", "request #4 (approval) for the user: ship?", "48 tests pass"] {
            XCTAssertNil(noteStatus(words), words)
        }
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
