import CoreGraphics
import TileLayout
@testable import MacTile
import XCTest

final class SpaceLayoutsTests: XCTestCase {
    func testTemporarySubsetDoesNotReplaceTheFullSpaceArrangement() throws {
        let display = CGRect(x: 0, y: 0, width: 1200, height: 800)
        var original = Layout()
        for id in TileID(1)...3 {
            XCTAssertTrue(original.insert(id, in: display, gap: 8, direction: .stacked))
        }
        let members = Set(original.ids)
        let expected = original.frames(in: display, gap: 8)
        var cache = SpaceLayouts()
        cache.remember(original, members: members, in: display, gap: 8)

        original.remove(1)
        XCTAssertTrue(cache.isPartialMatch(Set(original.ids)))
        XCTAssertFalse(cache.isPartialMatch([2, 4]))
        cache.remember(original, members: Set(original.ids), in: display, gap: 8)
        XCTAssertFalse(cache.isPartialMatch(Set(original.ids)))
        let restored = try XCTUnwrap(cache.bestMatch(members))
        XCTAssertEqual(restored.frames(in: display, gap: 8), expected)
    }

    func testExactSpaceBeatsAMoreRecentLayoutWithSharedWindows() throws {
        let display = CGRect(x: 0, y: 0, width: 1200, height: 800)
        var first = Layout()
        var second = Layout()
        for id in TileID(1)...2 {
            XCTAssertTrue(first.insert(id, in: display, gap: 8, direction: .sideBySide))
        }
        for id in [TileID(1), 3] {
            XCTAssertTrue(second.insert(id, in: display, gap: 8, direction: .stacked))
        }
        var cache = SpaceLayouts()
        cache.remember(first, members: Set(first.ids), in: display, gap: 8)
        cache.remember(second, members: Set(second.ids), in: display, gap: 8)

        let restored = try XCTUnwrap(cache.bestMatch([1, 2]))
        XCTAssertEqual(restored.frames(in: display, gap: 8), first.frames(in: display, gap: 8))
    }

    func testReturningToTheSameAreaKeepsAWindowThatDidNotFitUntiled() {
        let area = CGRect(x: 0, y: 0, width: 1400, height: 800)
        let minimum = CGSize(width: 720, height: 500)
        let members: Set<TileID> = [1, 2]
        var layout = Layout()
        XCTAssertTrue(layout.insert(1, in: area, gap: 4, direction: .automatic, minimumSize: minimum))
        XCTAssertFalse(layout.insert(2, in: area, gap: 4, direction: .automatic, minimumSize: minimum))
        var cache = SpaceLayouts()
        cache.remember(layout, members: members, in: area, gap: 4)

        XCTAssertEqual(cache.untiledMembers(members, in: area, gap: 4), [2])
        XCTAssertEqual(cache.untiledMembers(members, in: area.insetBy(dx: 0, dy: -100), gap: 4), [])
        XCTAssertEqual(cache.untiledMembers(members, in: area, gap: 8), [])
    }
}
