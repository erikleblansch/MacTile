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
        cache.remember(original, members: members)

        original.remove(1)
        XCTAssertTrue(cache.isPartialMatch(Set(original.ids)))
        XCTAssertFalse(cache.isPartialMatch([2, 4]))
        cache.remember(original, members: Set(original.ids))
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
        cache.remember(first, members: Set(first.ids))
        cache.remember(second, members: Set(second.ids))

        let restored = try XCTUnwrap(cache.bestMatch([1, 2]))
        XCTAssertEqual(restored.frames(in: display, gap: 8), first.frames(in: display, gap: 8))
    }
}
