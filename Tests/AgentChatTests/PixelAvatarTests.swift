import XCTest
@testable import AgentChat

final class PixelAvatarTests: XCTestCase {
    func testEveryAvatarIsTwelveByTwelveInKnownShadesAndDistinct() {
        for art in PixelAvatar.all {
            XCTAssertEqual(art.rows.count, 12, art.id)
            for row in art.rows {
                XCTAssertEqual(row.count, 12, "\(art.id): \(row)")
                XCTAssertTrue(row.allSatisfy { $0 == "." || PixelAvatar.shade($0, rgb: 0) != nil }, "\(art.id): \(row)")
            }
        }
        XCTAssertEqual(Set(PixelAvatar.all.map(\.id)).count, PixelAvatar.all.count)
        XCTAssertEqual(Set(PixelAvatar.all.map(\.rows)).count, PixelAvatar.all.count)
    }

    func testUnknownIdsFallBackToTheDefaults() {
        XCTAssertEqual(PixelAvatar.of(nil).id, "robot")
        XCTAssertEqual(PixelAvatar.of("griffin").id, "robot")
        XCTAssertEqual(PixelAvatar.rgb(""), 0x3E7BFA)
    }

    func testRetiredIdsResolveToTheirReplacements() {
        XCTAssertEqual(PixelAvatar.of("fox").id, "penguin")
        XCTAssertEqual(PixelAvatar.of("wizard").id, "bear")
        for id in ["penguin", "bear", "bunny", "wyrmling", "hatchling", "dragon"] { XCTAssertEqual(PixelAvatar.of(id).id, id) }
    }

    func testANameStillPicksFromTheOldTenSlots() {
        // The slots of robot, cat, fox, ghost, owl, frog, alien, slime, knight, wizard, with fox and wizard redrawn.
        XCTAssertEqual(PixelAvatar.byName.map(\.id), ["robot", "cat", "penguin", "ghost", "owl", "frog", "alien", "slime", "knight", "bear"])
    }
}
