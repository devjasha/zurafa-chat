#if os(macOS)
@testable import AgentChat
import XCTest

final class ChatApprovalTests: XCTestCase {
    let claude = ["Yes", "Yes, and don’t ask again for npm test", "No, and tell Claude what to do differently"]
    let auto = ["Yes, and use auto mode", "Yes, manually approve edits", "No, keep planning"]

    private func key(_ c: String, escape: Bool = false, ret: Bool = false, command: Bool = false, other: Bool = false,
                     empty: Bool = true, labels: [String]? = nil) -> ChatApprovalKey? {
        ChatApprovalKey.of(characters: c, escape: escape, isReturn: ret, command: command, otherModifiers: other, draftEmpty: empty, labels: labels ?? claude)
    }

    func testKeysPickOnlyWhileTheMessageBoxIsEmpty() {
        XCTAssertEqual(key("2"), .option(2))
        XCTAssertEqual(key("", escape: true), .no)
        XCTAssertNil(key("2", empty: false), "a digit typed into a message is text")
        XCTAssertNil(key("", escape: true, empty: false))
        XCTAssertNil(key("4"), "no option 4")
        XCTAssertNil(key("2", other: true), "⌃2 / ⌥2 are not answers")
        XCTAssertNil(key("2", command: true))
        XCTAssertNil(key("2", labels: []), "no menu yet: nothing to pick")
    }

    func testReturnNeverApprovesAndCommandReturnOnlyAPlainYes() {
        XCTAssertNil(key("\r", ret: true), "plain Return")
        XCTAssertEqual(key("\r", ret: true, command: true), .option(1))
        XCTAssertNil(key("\r", ret: true, command: true, labels: auto), "option 1 is auto mode")
        XCTAssertNil(key("\r", ret: true, command: true, labels: ["Yes, always allow", "No"]))
        XCTAssertNil(key("\r", ret: true, command: true, empty: false))
    }

    func testAutoModeTakesASecondPress() {
        var p = ChatPress(), now = Date()
        XCTAssertNil(p.press(1, labels: auto, now: now))
        XCTAssertTrue(p.isArmed(1, now: now))
        XCTAssertEqual(p.press(1, labels: auto, now: now.addingTimeInterval(1)), 1)
        XCTAssertNil(p.press(1, labels: auto, now: now), "arms again")
        XCTAssertNil(p.press(1, labels: auto, now: now.addingTimeInterval(5)), "too late: arms again")
        XCTAssertEqual(p.press(2, labels: auto, now: now), 2, "another option answers at once")
        XCTAssertFalse(p.isArmed(1, now: now))
        XCTAssertNil(p.press(7, labels: auto))
    }
}
#endif
