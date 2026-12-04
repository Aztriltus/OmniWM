// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import CoreVideo
@testable import OmniWM
import QuartzCore
import XCTest

final class OverviewDisplayCropTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1_000, height: 800)

    // MARK: Crop geometry

    func testLeftHalfOfARetinaDisplay() {
        let rect = OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 0, y: 0, width: 864, height: 1_117),
            displayFrame: CGRect(x: 0, y: 0, width: 1_728, height: 1_117),
            pictureWidth: 3_456,
            pictureHeight: 2_234
        )
        XCTAssertEqual(rect, CGRect(x: 0, y: 0, width: 0.5, height: 1))
    }

    /// AppKit frames grow upwards and the picture's rows run downwards: a window near the bottom of the screen sits
    /// in the last rows of the picture, and at the bottom of the layer's unit space.
    func testFlipsAppKitFramesIntoPictureRowsAndBackIntoLayerUnits() {
        let window = CGRect(x: 100, y: 50, width: 300, height: 200)
        XCTAssertEqual(
            OverviewDisplayCrop.pixelRect(windowFrame: window, displayFrame: display, pictureWidth: 1_000, pictureHeight: 800),
            CGRect(x: 100, y: 550, width: 300, height: 200)
        )
        assertRect(
            OverviewDisplayCrop.contentsRect(
                windowFrame: window, displayFrame: display, pictureWidth: 1_000, pictureHeight: 800
            ),
            CGRect(x: 0.1, y: 0.0625, width: 0.3, height: 0.25)
        )
    }

    func testBackingScaleDoublesThePixelRect() {
        let window = CGRect(x: 100, y: 50, width: 300, height: 200)
        XCTAssertEqual(
            OverviewDisplayCrop.pixelRect(windowFrame: window, displayFrame: display, pictureWidth: 2_000, pictureHeight: 1_600),
            CGRect(x: 200, y: 1_100, width: 600, height: 400)
        )
        assertRect(
            OverviewDisplayCrop.contentsRect(windowFrame: window, displayFrame: display, pictureWidth: 2_000, pictureHeight: 1_600),
            CGRect(x: 0.1, y: 0.0625, width: 0.3, height: 0.25)
        )
    }

    func testSecondaryDisplayLeftOfAndAboveTheMainOne() throws {
        let secondary = CGRect(x: -1_920, y: 200, width: 1_920, height: 1_080)
        let window = CGRect(x: -1_820, y: 280, width: 400, height: 300)
        XCTAssertEqual(
            OverviewDisplayCrop.pixelRect(windowFrame: window, displayFrame: secondary, pictureWidth: 1_920, pictureHeight: 1_080),
            CGRect(x: 100, y: 700, width: 400, height: 300)
        )
        let rect = try XCTUnwrap(OverviewDisplayCrop.contentsRect(
            windowFrame: window, displayFrame: secondary, pictureWidth: 1_920, pictureHeight: 1_080
        ))
        XCTAssertEqual(rect.minX, 100.0 / 1_920, accuracy: 1e-9)
        XCTAssertEqual(rect.minY, 80.0 / 1_080, accuracy: 1e-9)
        XCTAssertEqual(rect.width, 400.0 / 1_920, accuracy: 1e-9)
        XCTAssertEqual(rect.height, 300.0 / 1_080, accuracy: 1e-9)
    }

    func testFractionalEdgesRoundToWholePixels() {
        let pixels = OverviewDisplayCrop.pixelRect(
            windowFrame: CGRect(x: 0.2, y: 0, width: 755.8, height: 982),
            displayFrame: CGRect(x: 0, y: 0, width: 1_512, height: 982),
            pictureWidth: 3_024,
            pictureHeight: 1_964
        )
        XCTAssertEqual(pixels, CGRect(x: 0, y: 0, width: 1_512, height: 1_964))
    }

    func testAPictureSmallerThanTheBackingStoreStillMapsTheSameRectangle() {
        let rect = OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 500, y: 0, width: 500, height: 800),
            displayFrame: display,
            pictureWidth: 500,
            pictureHeight: 400
        )
        XCTAssertEqual(rect, CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
    }

    func testAWindowOffThePictureHasNoRectangle() {
        XCTAssertNil(OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 2_000, y: 0, width: 100, height: 100),
            displayFrame: display, pictureWidth: 1_000, pictureHeight: 800
        ))
        XCTAssertNil(OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 10, y: 10, width: 100, height: 100),
            displayFrame: display, pictureWidth: 0, pictureHeight: 800
        ))
    }

    // MARK: Which windows the display picture serves

    func testSideBySideTilesComeFromTheDisplayPicture() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 8, y: 8, width: 488, height: 784)),
            .init(frame: CGRect(x: 504, y: 8, width: 488, height: 784))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.displayPicture, .displayPicture])
    }

    func testTilesSharingAnEdgeDoNotOverlap() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 0, y: 0, width: 500, height: 800)),
            .init(frame: CGRect(x: 500, y: 0, width: 500, height: 800))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.displayPicture, .displayPicture])
    }

    func testOverlappingFloatingWindowsGetTheirOwnStills() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            .init(frame: CGRect(x: 300, y: 200, width: 400, height: 300)),
            .init(frame: CGRect(x: 600, y: 500, width: 300, height: 200))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.ownStill, .ownStill, .displayPicture])
    }

    // MARK: Include-only picture (the owner's MacBook, 2026-12-04)

    /// 1736 x 1133 pt at 2x with a notch: the menu bar is 45 pt, tiled windows sit 6 pt below it and above the
    /// bottom, 1076 pt tall. Frames are AppKit (y up).
    private let macBook = CGRect(x: 0, y: 0, width: 1_736, height: 1_133)
    private func tile(_ x: CGFloat, _ width: CGFloat) -> CGRect {
        CGRect(x: x, y: 6, width: width, height: 1_076)
    }

    private func managed(
        _ id: UInt32, _ app: String, _ frame: CGRect, drawn: Bool = true, included: Bool = true
    ) -> OverviewDisplayCrop.Window {
        .init(frame: frame, isDrawn: drawn, windowId: id, isIncluded: included, appName: app)
    }

    /// The reading of 13:56: CleanShot X keeps an invisible always-on-top window (350 x 1088 pt at the left edge) in
    /// front of Claude. It is not in the picture (only managed windows are included), so nothing of another process
    /// can be in front of a card: Claude is cut. The front-to-back list still holds CleanShot's id; it is ignored.
    func testAnotherAppsWindowInFrontOfACardNoLongerCounts() {
        let claude = CGRect(x: 6, y: 6, width: 1_148, height: 1_076)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(4, "Claude", claude)],
            displayFrame: macBook,
            frontToBack: [900, 4]
        )
        XCTAssertEqual(verdicts, [.displayPicture])
    }

    /// The state behind `crops=0` at 13:01: a 1148 pt column fully on screen is cut; the column cut by the left edge
    /// is `off`; windows parked off the display are not drawn.
    func testTheOwnersStripCutsTheColumnFullyOnScreen() {
        let claude = tile(583, 1_148)
        let slack = tile(-282, 859)
        let settings = CGRect(x: -739, y: 213, width: 740, height: 625)
        let chrome = tile(1_735, 1_724)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [
                managed(4, "Claude", claude), managed(5, "Slack", slack), managed(6, "System Settings", settings),
                managed(8, "Google Chrome", chrome)
            ],
            displayFrame: macBook,
            frontToBack: [77, 4, 5, 6, 8]
        )
        XCTAssertEqual(verdicts, [
            .displayPicture,
            .ownStill(.init(reason: .off, by: "display", byFrame: macBook)),
            .offDisplay,
            .offDisplay
        ])
    }

    func testAFloatingWindowInFrontOfATileCoversOnlyTheTile() {
        let left = tile(6, 859)
        let right = tile(871, 859)
        let float = CGRect(x: 700, y: 300, width: 400, height: 300)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(1, "Slack", left), managed(2, "Telegram", right), managed(3, "Finder", float)],
            displayFrame: macBook,
            frontToBack: [3, 2, 1]
        )
        XCTAssertEqual(verdicts, [
            .ownStill(.init(reason: .overlap, by: "Finder", byFrame: float)),
            .ownStill(.init(reason: .overlap, by: "Finder", byFrame: float)),
            .displayPicture
        ])
    }

    func testOnlyAWindowInFrontCovers() {
        let back = CGRect(x: 100, y: 100, width: 600, height: 600)
        let front = CGRect(x: 1_000, y: 100, width: 600, height: 600)
        let overlapping = CGRect(x: 500, y: 300, width: 300, height: 200)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(1, "Notes", back), managed(2, "Mail", front), managed(3, "Finder", overlapping)],
            displayFrame: macBook,
            frontToBack: [3, 1, 2]
        )
        XCTAssertEqual(verdicts[0], .ownStill(.init(reason: .overlap, by: "Finder", byFrame: overlapping)))
        XCTAssertEqual(verdicts[1], .displayPicture)
        XCTAssertEqual(verdicts[2], .displayPicture)
    }

    func testAnInactiveTabInFrontOfTheShownTabCoversItAndBehindItDoesNot() {
        let column = tile(583, 1_148)
        let windows = [managed(4, "Claude", column), managed(7, "Claude", column, drawn: false)]
        XCTAssertEqual(
            OverviewDisplayCrop.verdicts(for: windows, displayFrame: macBook, frontToBack: [7, 4]),
            [.ownStill(.init(reason: .tab, by: "Claude", byFrame: column)), .offDisplay]
        )
        XCTAssertEqual(
            OverviewDisplayCrop.verdicts(for: windows, displayFrame: macBook, frontToBack: [4, 7]),
            [.displayPicture, .offDisplay]
        )
    }

    /// A window ScreenCaptureKit did not list yet is not in the picture: it gets its own still, and covers nothing
    /// in the picture, so the window behind it is still cut exactly.
    func testAWindowNotInThePictureIsNotCutAndCoversNothing() {
        let back = tile(6, 1_148)
        let newWindow = CGRect(x: 300, y: 300, width: 400, height: 300)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(1, "Claude", back), managed(2, "Finder", newWindow, included: false)],
            displayFrame: macBook,
            frontToBack: [2, 1]
        )
        XCTAssertEqual(verdicts, [.displayPicture, .ownStill(.init(reason: .unlisted))])
    }

    func testAWindowTheServerDoesNotListOnScreenIsNotCut() {
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(4, "Claude", tile(583, 1_148))], displayFrame: macBook, frontToBack: [1, 2]
        )
        XCTAssertEqual(verdicts, [.ownStill(.init(reason: .unlisted))])
    }

    func testWithoutTheServerListIncludedWindowsAreCheckedBothWays() {
        let first = CGRect(x: 100, y: 100, width: 400, height: 300)
        let second = CGRect(x: 300, y: 200, width: 400, height: 300)
        let outside = CGRect(x: 300, y: 200, width: 400, height: 300)
        XCTAssertEqual(
            OverviewDisplayCrop.sources(
                for: [managed(1, "A", first), managed(2, "B", second)], displayFrame: macBook
            ),
            [.ownStill, .ownStill]
        )
        XCTAssertEqual(
            OverviewDisplayCrop.sources(
                for: [managed(1, "A", first), managed(2, "B", outside, included: false)], displayFrame: macBook
            ),
            [.displayPicture, .ownStill]
        )
    }

    func testFrontToBackKeepsTheServerOrderAndReadsOnlyIds() {
        let list: [[String: Any]] = [
            [kCGWindowNumber as String: NSNumber(value: 9), kCGWindowOwnerName as String: "App"],
            [kCGWindowOwnerName as String: "No id"],
            [kCGWindowNumber as String: NSNumber(value: 3)]
        ]
        XCTAssertEqual(OverviewDisplayCrop.frontToBack(from: list), [9, 3])
    }

    // MARK: Filter plan

    func testEveryListedShownWindowIsIncluded() {
        let a = WindowToken(pid: 1, windowId: 10)
        let b = WindowToken(pid: 2, windowId: 20)
        let plan = OverviewDisplayFilterPlan.plan(shown: [a, b, a]) { _ in true }
        XCTAssertEqual(plan, .init(included: [a, b], missing: []))
    }

    /// A window opened since the last list is left out of the picture (and the list refreshed), never the whole
    /// display without this app: that would let other apps' windows back into the crops.
    func testAWindowMissingFromTheListIsLeftOutNotTheFilter() {
        let a = WindowToken(pid: 1, windowId: 10)
        let b = WindowToken(pid: 2, windowId: 20)
        let plan = OverviewDisplayFilterPlan.plan(shown: [a, b]) { $0 == a }
        XCTAssertEqual(plan, .init(included: [a], missing: [b]))
        XCTAssertEqual(OverviewDisplayFilterPlan.plan(shown: [b]) { $0 == a }, .init(included: [], missing: [b]))
    }

    // MARK: Log

    func testReasonCountsInReasonOrderWithoutZeros() {
        let counts = OverviewDisplayCrop.reasonCounts([
            .init(reason: .unlisted), .init(reason: .off), .init(reason: .overlap), .init(reason: .unlisted),
            .init(reason: .off), .init(reason: .tab)
        ])
        XCTAssertEqual(counts, "off:2,unlisted:2,tab:1,overlap:1")
        XCTAssertNil(OverviewDisplayCrop.reasonCounts([]))
    }

    func testTheExplainedRejectionIsTheFirstThatIsNotJustOffScreen() {
        let off = (appName: "Slack", frame: tile(-282, 859), rejection: OverviewDisplayCrop.Rejection(reason: .off))
        let covered = (
            appName: "Claude", frame: tile(583, 1_148),
            rejection: OverviewDisplayCrop.Rejection(reason: .overlap, by: "Finder", byFrame: macBook)
        )
        XCTAssertEqual(OverviewDisplayCrop.explained([off, covered])?.appName, "Claude")
        XCTAssertEqual(OverviewDisplayCrop.explained([off])?.appName, "Slack")
        XCTAssertNil(OverviewDisplayCrop.explained([]))
    }

    func testRejectLineFormat() {
        XCTAssertEqual(
            OverviewDisplayCrop.rejectLine(
                appName: "Claude",
                frame: CGRect(x: 583, y: 6, width: 1_148, height: 1_076),
                rejection: .init(reason: .overlap, by: "Finder", byFrame: CGRect(x: 700, y: 300, width: 400, height: 300))
            ),
            "overview_crop_reject window=Claude reason=overlap by=Finder frames=583,6,1148x1076 700,300,400x300"
        )
        XCTAssertEqual(
            OverviewDisplayCrop.rejectLine(
                appName: "", frame: CGRect(x: 0.4, y: 5.6, width: 10, height: 10), rejection: .init(reason: .unlisted)
            ),
            "overview_crop_reject window=- reason=unlisted by=- frames=0,6,10x10 -"
        )
    }

    func testAnOverlapJustPastTheToleranceCounts() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 0, y: 0, width: 503, height: 800)),
            .init(frame: CGRect(x: 500, y: 0, width: 500, height: 800))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.ownStill, .ownStill])
    }

    func testAnInactiveTabStackedUnderTheActiveOneBlocksTheCrop() {
        let frame = CGRect(x: 100, y: 0, width: 600, height: 800)
        let sources = OverviewDisplayCrop.sources(
            for: [.init(frame: frame), .init(frame: frame)],
            displayFrame: display
        )
        XCTAssertEqual(sources, [.ownStill, .ownStill])
    }

    func testPartlyOffScreenAndFullscreenWindowsGetTheirOwnStills() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 900, y: 0, width: 300, height: 800)),
            .init(frame: display, isNativeFullscreen: true)
        ], displayFrame: display)
        XCTAssertEqual(sources, [.ownStill, .ownStill])
    }

    func testParkedWindowsAndEdgeSliversAreOffTheDisplayAndOverlapNothing() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 2_000, y: 0, width: 500, height: 800)),
            .init(frame: CGRect(x: 999, y: 0, width: 500, height: 800)),
            .init(frame: CGRect(x: 500, y: 0, width: 500, height: 800)),
            .init(frame: .zero)
        ], displayFrame: display)
        XCTAssertEqual(sources, [.offDisplay, .offDisplay, .displayPicture, .offDisplay])
    }

    /// The strip as it is on screen: tiles 6 pt apart, the shown tab of a tabbed column with its hidden tab sharing
    /// the column's frame, a neighbour parked at each edge with half a point showing, a float in the desktop tile
    /// overlapping nothing, and one hanging over a tile. Every tile but the one under the float is cut from the
    /// picture.
    func testTiledWindowsSixPointsApartWithTabsAndParkedNeighboursComeFromThePicture() {
        let screen = CGRect(x: 0, y: 0, width: 1_728, height: 1_117)
        let top: CGFloat = 1_117 - 38
        func tile(_ x: CGFloat, _ width: CGFloat) -> CGRect {
            CGRect(x: x, y: 6, width: width, height: top - 6)
        }
        let first = tile(6, 560)
        let tabbed = tile(first.maxX + 6, 560)
        let third = tile(tabbed.maxX + 6, 584)
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: first),
            .init(frame: tabbed),
            .init(frame: tabbed, isDrawn: false),
            .init(frame: third),
            .init(frame: CGRect(x: -899.5, y: 6, width: 900, height: top - 6)),
            .init(frame: CGRect(x: 1_727.5, y: 6, width: 900, height: top - 6)),
            .init(frame: CGRect(x: 300, y: 300, width: 200, height: 150)),
            .init(frame: CGRect(x: third.minX + 50, y: 200, width: 300, height: 200))
        ], displayFrame: screen)
        XCTAssertEqual(sources, [
            .ownStill, .displayPicture, .offDisplay, .ownStill, .offDisplay, .offDisplay, .ownStill, .ownStill
        ])
    }

    func testTilesSixPointsApartNeverCountAsOverlapping() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 6, y: 6, width: 491, height: 788)),
            .init(frame: CGRect(x: 503, y: 6, width: 491, height: 788))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.displayPicture, .displayPicture])
    }

    /// The hidden tab of a tabbed column is not drawn: it neither blocks its shown tab nor gets cut itself.
    func testAHiddenTabNeitherBlocksTheShownTabNorIsCut() {
        let column = CGRect(x: 100, y: 0, width: 600, height: 800)
        let sources = OverviewDisplayCrop.sources(
            for: [.init(frame: column), .init(frame: column, isDrawn: false)],
            displayFrame: display
        )
        XCTAssertEqual(sources, [.displayPicture, .offDisplay])
    }

    // MARK: The crop on a layer

    /// Renders a layer through Core Animation's software renderer: a picture whose top half is red and bottom half
    /// blue, cropped to a window in the top half of the screen, must show red.
    @MainActor
    func testTheCropShowsTheWindowsOwnRowsOnALayer() throws {
        let picture = try makeTwoBandPicture(width: 8, height: 8)
        let screen = CGRect(x: 0, y: 0, width: 8, height: 8)
        let topWindow = CGRect(x: 0, y: 4, width: 8, height: 4)
        let bottomWindow = CGRect(x: 0, y: 0, width: 8, height: 4)
        XCTAssertEqual(try renderedColor(picture, window: topWindow, screen: screen), .red)
        XCTAssertEqual(try renderedColor(picture, window: bottomWindow, screen: screen), .blue)
    }

    func testACropSharesTheSurfaceAndCountsOnlyItsRectangle() throws {
        let picture = try makeOverviewPreviewFrame(width: 200, height: 100)
        let crop = OverviewPreviewFrame(cropping: picture, to: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        XCTAssertTrue(crop.surface === picture.surface)
        XCTAssertTrue(crop.isDisplayCrop)
        XCTAssertFalse(picture.isDisplayCrop)
        XCTAssertEqual(crop.contentPixelCount, 10_000)
        XCTAssertEqual(picture.contentPixelCount, 20_000)
        let handle = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        XCTAssertTrue(crop.covers(OverviewPreviewRequest(handle: handle, pixelWidth: 100, pixelHeight: 100)))
        XCTAssertFalse(crop.covers(OverviewPreviewRequest(handle: handle, pixelWidth: 120, pixelHeight: 100)))
    }

    private func assertRect(_ actual: CGRect?, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else { return XCTFail("No rectangle", file: file, line: line) }
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 1e-9, file: file, line: line)
    }

    private enum Band {
        case red, blue, other
    }

    private func makeTwoBandPicture(width: Int, height: Int) throws -> OverviewPreviewFrame {
        let picture = try makeOverviewPreviewFrame(width: width, height: height)
        let surface = picture.surface
        XCTAssertEqual(surface.lock(options: [], seed: nil), 0)
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        for row in 0 ..< height {
            for column in 0 ..< width {
                let offset = row * surface.bytesPerRow + column * 4
                // BGRA: the first rows of memory are the top of the picture.
                bytes[offset] = row < height / 2 ? 0 : 255
                bytes[offset + 1] = 0
                bytes[offset + 2] = row < height / 2 ? 255 : 0
                bytes[offset + 3] = 255
            }
        }
        XCTAssertEqual(surface.unlock(options: [], seed: nil), 0)
        return picture
    }

    @MainActor
    private func renderedColor(_ picture: OverviewPreviewFrame, window: CGRect, screen: CGRect) throws -> Band {
        let rect = try XCTUnwrap(OverviewDisplayCrop.contentsRect(
            windowFrame: window, displayFrame: screen,
            pictureWidth: picture.surface.width, pictureHeight: picture.surface.height
        ))
        let crop = OverviewPreviewFrame(cropping: picture, to: rect)
        let layer = CALayer()
        layer.frame = CGRect(x: 0, y: 0, width: 16, height: 16)
        layer.contentsGravity = .resize
        layer.contents = crop.surface
        layer.contentsRect = crop.contentsRect
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        layer.render(in: context)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let offset = (8 * 16 + 8) * 4
        let red = pixels[offset]
        let blue = pixels[offset + 2]
        if red > 200, blue < 50 { return .red }
        if blue > 200, red < 50 { return .blue }
        return .other
    }
}
