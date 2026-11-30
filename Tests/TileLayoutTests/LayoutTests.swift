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

    func testGridRoundingGivesSpareSpaceToTheNeighborAndKeepsTheGap() {
        var layout = pair()

        XCTAssertTrue(layout.fitGrid(2, size: CGSize(width: 489, height: 600),
                                     in: area, gap: 8, preservingSizesOf: [2]))

        XCTAssertEqual(layout.frames(in: area, gap: 8), [
            1: CGRect(x: 0, y: 0, width: 503, height: 600),
            2: CGRect(x: 511, y: 0, width: 489, height: 600),
        ])
    }

    func testGridRoundingKeepsTheSizeOfTheOtherGridWindow() {
        var layout = pair()

        XCTAssertFalse(layout.fitGrid(2, size: CGSize(width: 489, height: 600),
                                      in: area, gap: 8, preservingSizesOf: [1, 2]))

        XCTAssertEqual(layout.frames(in: area, gap: 8), pair().frames(in: area, gap: 8))
    }

    func testLargerGapRespectsTileMinimumWithoutChangingSplitRatio() {
        let display = CGRect(x: 0, y: 0, width: 340, height: 600)
        let narrowGap = Layout.inset(display, gap: 8)
        var layout = Layout()
        XCTAssertTrue(layout.insert(1, in: narrowGap, gap: 8, direction: .sideBySide))
        XCTAssertTrue(layout.insert(2, in: narrowGap, gap: 8, direction: .sideBySide))
        XCTAssertTrue(layout.resize(1, to: CGRect(x: 8, y: 8, width: 120, height: 584), in: narrowGap, gap: 8))
        let resized = layout.frames(in: narrowGap, gap: 8)

        let wideGap = Layout.inset(display, gap: 32)
        XCTAssertEqual(layout.frames(in: wideGap, gap: 32), [
            1: CGRect(x: 32, y: 32, width: 120, height: 536),
            2: CGRect(x: 184, y: 32, width: 124, height: 536),
        ])
        XCTAssertEqual(layout.frames(in: narrowGap, gap: 8), resized)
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

    func testAutomaticSplitUsesOtherAxisWhenLongestSideIsTooShort() {
        let small = CGRect(x: 0, y: 0, width: 205, height: 180)
        var layout = Layout()
        XCTAssertTrue(layout.insert(1, in: small, gap: 8, direction: .automatic))
        XCTAssertFalse(layout.insert(2, in: small, gap: 8, direction: .sideBySide))

        XCTAssertTrue(layout.insert(2, in: small, gap: 8, direction: .automatic))

        XCTAssertEqual(layout.frames(in: small, gap: 8), [
            1: CGRect(x: 0, y: 0, width: 205, height: 86),
            2: CGRect(x: 0, y: 94, width: 205, height: 86),
        ])
    }

    func testSixWideWindowsCanBePackedWhenEvenBisectingProducesUndersizedTiles() throws {
        let display = CGRect(x: 4, y: 37, width: 1462, height: 837)
        let windowIDs = Array(TileID(1)...6)
        let minimum = CGSize(width: 420, height: 240)
        let sizes = Dictionary(uniqueKeysWithValues: windowIDs.map { ($0, minimum) })
        var oldLayout = Layout()
        for id in windowIDs {
            XCTAssertTrue(oldLayout.insert(id, in: display, gap: 4, direction: .automatic))
        }
        XCTAssertTrue(oldLayout.frames(in: display, gap: 4).values.contains {
            $0.width < minimum.width || $0.height < minimum.height
        })

        let packed = try XCTUnwrap(Layout.packing(windowIDs, minimumSizes: sizes, in: display, gap: 4))
        let frames = packed.frames(in: display, gap: 4)
        XCTAssertEqual(Set(frames.keys), Set(windowIDs))
        for (id, frame) in frames {
            XCTAssertTrue(display.contains(frame))
            XCTAssertGreaterThanOrEqual(frame.width, minimum.width)
            XCTAssertGreaterThanOrEqual(frame.height, minimum.height)
            XCTAssertTrue(frames.allSatisfy { $0.key == id || !$0.value.intersects(frame) })
        }
    }

    func testPackingRejectsWindowsThatCannotFitTogether() {
        let display = CGRect(x: 0, y: 0, width: 990, height: 700)
        let minimum = CGSize(width: 500, height: 360)
        XCTAssertNil(Layout.packing([1, 2], minimumSizes: [1: minimum, 2: minimum], in: display, gap: 8))
    }

    private func pair() -> Layout {
        var layout = Layout()
        XCTAssertTrue(layout.insert(1, in: area, gap: 8, direction: .automatic))
        XCTAssertTrue(layout.insert(2, in: area, gap: 8, direction: .automatic))
        return layout
    }
}
