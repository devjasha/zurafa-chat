import XCTest
@testable import AgentChat

final class ZurTagTests: XCTestCase {
    func testTagIsTakenOut() {
        let tag = Completion.zurTag("@web fix the login", zurs: ["web", "api"], files: [])
        XCTAssertEqual(tag?.zur, "web")
        XCTAssertEqual(tag?.text, "fix the login")
        XCTAssertEqual(Completion.zurTag("fix @api the login", zurs: ["web", "api"], files: [])?.text, "fix the login")
        XCTAssertEqual(Completion.zurTag("@api", zurs: ["api"], files: [])?.text, "")
    }

    func testANoteNamesItsZurOnItsHost() {
        var there = ChatZur(name: "giratina", avatar: "owl", color: "teal")
        there.host = "studio"
        let here = ChatZur(name: "giratina", avatar: "fox", color: "red"), other = ChatZur(name: "victini", avatar: "cat", color: "pink")
        XCTAssertEqual(ChatZur.sender("giratina@studio", in: [here, there, other])?.host, "studio")
        XCTAssertEqual(ChatZur.sender("giratina", in: [there, here])?.host, nil, "this machine's first")
        XCTAssertEqual(ChatZur.sender("giratina@laptop", in: [there])?.host, "studio", "a host it doesn't know takes any of that name")
        XCTAssertNil(ChatZur.sender("fix-paste", in: [here, other]))
        XCTAssertEqual(noteSender("@x").name, "@x")
    }

    func testFirstZurWins() {
        XCTAssertEqual(Completion.zurTag("@api and @web", zurs: ["web", "api"], files: [])?.zur, "api")
    }

    func testFilesAndStrangersStayMentions() {
        XCTAssertNil(Completion.zurTag("look at @web", zurs: ["web"], files: ["web/", "README.md"]), "a folder of that name")
        XCTAssertNil(Completion.zurTag("look at @web", zurs: ["web"], files: ["web"]), "a file of that name")
        XCTAssertNil(Completion.zurTag("ask @bob", zurs: ["web"], files: []))
        XCTAssertNil(Completion.zurTag("mail me@web", zurs: ["web"], files: []), "only a word that starts with @")
    }

    func testZursAreSuggestedFirst() {
        let s = Completion.suggestions("ask @w", commands: [], files: ["web.txt", "src/"], zurs: ["web", "api"])
        XCTAssertEqual(s.map(\.insert), ["@web", "@web.txt"])
        XCTAssertEqual(Completion.suggestions("ask @", commands: [], files: [], zurs: ["web", "api"]).map(\.insert), ["@api", "@web"])
    }
}
