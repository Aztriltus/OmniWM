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

    func testAWindowTheTilerDoesNotManageOverACardKeepsItOutOfThePicture() {
        let banner = CGRect(x: 600, y: 650, width: 380, height: 120)
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 8, y: 8, width: 488, height: 784)),
            .init(frame: CGRect(x: 504, y: 8, width: 488, height: 784))
        ], displayFrame: display, foreignFrames: [banner])
        XCTAssertEqual(sources, [.displayPicture, .ownStill])
    }

    func testOnlyOtherProcessesUnmanagedOnScreenWindowsCountAsForeign() {
        func entry(_ id: UInt32, pid: Int, layer: Int, alpha: Double = 1, owner: String = "App") -> [String: Any] {
            [
                kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
                kCGWindowAlpha as String: alpha, kCGWindowOwnerName as String: owner,
                kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": 300, "Height": 100]
            ]
        }
        let frames = OverviewDisplayCrop.foreignFrames(
            in: [
                entry(1, pid: 50, layer: 23),
                entry(2, pid: 99, layer: 23),
                entry(3, pid: 50, layer: 0),
                entry(4, pid: 50, layer: Int(CGWindowLevelForKey(.desktopWindow))),
                entry(5, pid: 50, layer: Int(CGWindowLevelForKey(.mainMenuWindow))),
                entry(6, pid: 50, layer: Int(CGWindowLevelForKey(.dockWindow)), owner: "Dock"),
                entry(7, pid: 50, layer: 23, alpha: 0),
                entry(8, pid: 50, layer: 101)
            ],
            ownProcess: 99,
            knownWindowIds: [3],
            toAppKit: { $0 }
        )
        XCTAssertEqual(frames.count, 2, "the banner (1) and the popover (8) only")
        XCTAssertEqual(frames.first, CGRect(x: 10, y: 20, width: 300, height: 100))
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
