import CoreGraphics
@testable import MacTile
import XCTest

final class WindowPlacementTests: XCTestCase {
    private let initial = CGRect(x: 98, y: 111, width: 500, height: 398)
    private let tile = CGRect(x: 737, y: 459, width: 729, height: 419)

    func testGridSizedWindowStaysWithinItsTile() {
        var frame = initial
        let placed = AccessibleWindow.place(in: tile, from: initial, fittingTile: true, readFrame: { frame },
                                            setPosition: { frame.origin = $0 }, setSize: { requested in
            frame.size = CGSize(width: ((requested.width - 1) / 10).rounded() * 10 + 1,
                                height: (requested.height / 15).rounded(.down) * 15 + 8)
        })

        XCTAssertEqual(placed, CGRect(x: 737, y: 459, width: 721, height: 413))
    }

    func testWindowWithLargeMinimumIsRejected() {
        var frame = initial
        let small = CGRect(x: 4, y: 37, width: 280, height: 180)
        let placed = AccessibleWindow.place(in: small, from: initial, fittingTile: true, readFrame: { frame },
                                            setPosition: { frame.origin = $0 }, setSize: { requested in
            frame.size = CGSize(width: max(requested.width, 350), height: requested.height)
        })

        XCTAssertEqual(placed, nil)
    }

    func testMinimumWidthJustAboveTheTileIsReportedAfterSizeRetries() {
        let tile = CGRect(x: 735, y: 37, width: 731, height: 839)
        var frame = CGRect(x: 730, y: 37, width: 736, height: 839)
        var minimum: CGSize?

        let placed = AccessibleWindow.place(in: tile, from: frame, fittingTile: true, readFrame: { frame },
                                            setPosition: { frame.origin = $0 }, setSize: { requested in
            frame.size = CGSize(width: max(requested.width, 736), height: requested.height)
        }, constrainedTo: { minimum = $0 })

        XCTAssertNil(placed)
        XCTAssertEqual(minimum, CGSize(width: 736, height: 0))
    }

    func testTerminalUsesTheClosestGridSizeAndBalancesTheRemainder() {
        let tile = CGRect(x: 8, y: 33, width: 716, height: 419)
        var frame = initial
        let placed = AccessibleWindow.place(in: tile, from: initial, fittingTile: true, centersInTile: true,
                                            readFrame: { frame }, setPosition: { frame.origin = $0 }, setSize: { requested in
            frame.size = CGSize(width: ((requested.width - 1) / 10).rounded() * 10 + 1,
                                height: (requested.height / 15).rounded(.down) * 15 + 8)
        })

        XCTAssertEqual(placed, CGRect(x: 10, y: 36, width: 711, height: 413))
    }

    func testNearSizeDoesNotPermitOverlapWithTheNextTile() {
        let tile = CGRect(x: 8, y: 33, width: 400, height: 300)
        var frame = CGRect(x: 8, y: 33, width: 401, height: 300)
        let placed = AccessibleWindow.place(in: tile, from: frame, fittingTile: true,
                                            readFrame: { frame }, setPosition: { frame.origin = $0 }, setSize: { frame.size = $0 })

        XCTAssertEqual(placed, tile)
    }

    func testTerminalRoundingKeepsTheInteriorEdgesAligned() {
        let area = CGRect(x: 8, y: 33, width: 1444, height: 844)
        let tile = CGRect(x: 8, y: 33, width: 716, height: 419)
        var frame = initial
        let placed = AccessibleWindow.place(in: tile, from: initial, fittingTile: true, centersInTile: true,
                                            tileArea: area, readFrame: { frame }, setPosition: { frame.origin = $0 },
                                            setSize: { _ in frame.size = CGSize(width: 711, height: 413) })

        XCTAssertEqual(placed, CGRect(x: 13, y: 39, width: 711, height: 413))
    }

    func testExactFrameRestoreDoesNotAcceptARoundedSize() {
        var frame = tile
        let placed = AccessibleWindow.place(in: initial, from: tile, fittingTile: false, readFrame: { frame },
                                            setPosition: { frame.origin = $0 }, setSize: { requested in
            frame.size = CGSize(width: requested.width, height: requested.height - 8)
        })

        XCTAssertEqual(placed, nil)
    }
}
