import CoreGraphics
import TileLayout
import XCTest

final class LayoutTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 600)

    func testThirdWindowSplitsLargestTileOnItsLongestDimension() {
        var layout = Layout()
        for id in TileID(1)...3 {
            XCTAssertTrue(layout.insert(id, in: area, gap: 8, direction: .automatic))
        }

        XCTAssertEqual(layout.frames(in: area, gap: 8), [
            1: CGRect(x: 0, y: 0, width: 496, height: 296),
            2: CGRect(x: 504, y: 0, width: 496, height: 600),
            3: CGRect(x: 0, y: 304, width: 496, height: 296),
        ])
    }

    func testRemovingWindowGivesItsSiblingTheVacatedSpace() {
        var layout = pair()

        layout.remove(1)

        XCTAssertEqual(layout.frames(in: area, gap: 8), [2: area])
    }

    func testResizingOneWindowMovesItsNeighborsEdgeAndPreservesGap() {
        var layout = pair()
        let resized = CGRect(x: 0, y: 0, width: 690, height: 600)

        XCTAssertTrue(layout.resize(1, to: resized, in: area, gap: 8))

        XCTAssertEqual(layout.frames(in: area, gap: 8), [
            1: resized, 2: CGRect(x: 698, y: 0, width: 302, height: 600),
        ])
    }

    func testResizeStopsAtNeighborMinimum() {
        var layout = pair()
        let oversized = CGRect(x: 0, y: 0, width: 985, height: 600)

        XCTAssertTrue(layout.resize(1, to: oversized, in: area, gap: 8))

        XCTAssertEqual(layout.frames(in: area, gap: 8)[2], CGRect(x: 880, y: 0, width: 120, height: 600))
    }

    func testDragInsertsWindowOnChosenSideOfDestination() {
        var layout = pair()

        XCTAssertTrue(layout.move(2, near: CGPoint(x: 40, y: 80), in: area, gap: 8))

        XCTAssertEqual(layout.frames(in: area, gap: 8), [
            2: CGRect(x: 0, y: 0, width: 1000, height: 296),
            1: CGRect(x: 0, y: 304, width: 1000, height: 296),
        ])
    }

    func testInsertionLeavesExistingTileAloneWhenMinimumSizeCannotFit() {
        var layout = Layout()
        let small = CGRect(x: -400, y: 26, width: 245, height: 160)
        XCTAssertTrue(layout.insert(1, in: small, gap: 8, direction: .sideBySide))

        XCTAssertFalse(layout.insert(2, in: small, gap: 8, direction: .sideBySide))

        XCTAssertEqual(layout.frames(in: small, gap: 8), [1: small])
    }

    private func pair() -> Layout {
        var layout = Layout()
        XCTAssertTrue(layout.insert(1, in: area, gap: 8, direction: .automatic))
        XCTAssertTrue(layout.insert(2, in: area, gap: 8, direction: .automatic))
        return layout
    }
}
