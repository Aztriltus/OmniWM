// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Every picture source fills its card exactly, in the same place, so switching source never moves the picture.
/// The owner's report of 2026-12-04: an empty strip under each card's picture, and the picture jumping up into it.
final class OverviewPictureFitTests: XCTestCase {
    private let macBook = CGRect(x: 0, y: 0, width: 1_736, height: 1_133)
    private let windows = [
        CGRect(x: 583, y: 6, width: 1_148, height: 1_076),
        CGRect(x: 6, y: 6, width: 859, height: 1_076),
        CGRect(x: 300, y: 213, width: 740, height: 625),
        CGRect(x: 1_000, y: 6, width: 333, height: 1_076)
    ]

    /// The card's picture area for a window drawn at `scale` (the card less its 1 pt inset all round).
    private func clip(for window: CGRect, scale: CGFloat) -> CGRect {
        CGRect(x: 0, y: 0, width: window.width * scale, height: window.height * scale).insetBy(dx: 1, dy: 1)
    }

    func testTheDisplayCropFillsTheCard() throws {
        for window in windows {
            for scale: CGFloat in [0.2, 0.37, 0.6] {
                let rect = try XCTUnwrap(OverviewDisplayCrop.contentsRect(
                    windowFrame: window, displayFrame: macBook, pictureWidth: 3_472, pictureHeight: 2_266
                ))
                let content = CGSize(width: 3_472 * rect.width, height: 2_266 * rect.height)
                let card = clip(for: window, scale: scale)
                XCTAssertEqual(OverviewRenderGeometry.pictureRect(contentSize: content, in: card, inset: 1), card)
            }
        }
    }

    /// Stills and streams are asked for at `requestedPixels`; at every drawn size the picture fills the card.
    func testStillsAndStreamsAtEveryRequestedSizeFillTheCard() {
        for window in windows {
            for scale in stride(from: CGFloat(0.05), through: 0.6, by: 0.0117) {
                for backing: CGFloat in [1, 2] {
                    let card = clip(for: window, scale: scale)
                    let pixels = OverviewCapturePolicy.requestedPixels(
                        drawnSize: card.size, backingScale: backing, windowSize: window.size
                    )
                    let content = CGSize(width: pixels.width, height: pixels.height)
                    XCTAssertEqual(
                        OverviewRenderGeometry.pictureRect(contentSize: content, in: card, inset: 1), card,
                        "\(window.size) at \(scale) x\(backing): \(pixels)"
                    )
                }
            }
        }
    }

    /// The old request rounded each side to 64 pixels apart: 448 × 384 for a 402 × 377 pt card of a 1148 × 1076
    /// window. Such a picture is not stretched to fill (it is not the window's shape); `requestedPixels` no longer
    /// asks for one.
    func testALetterboxedPictureIsNotStretchedToFill() {
        let card = CGRect(x: 0, y: 0, width: 402, height: 377)
        XCTAssertNotEqual(
            OverviewRenderGeometry.pictureRect(contentSize: CGSize(width: 448, height: 384), in: card, inset: 1), card
        )
    }

    /// A picture of another shape is still fitted and centred, never stretched or pinned to one edge.
    func testAPictureOfAnotherShapeIsCentred() {
        let card = CGRect(x: 0, y: 0, width: 400, height: 300)
        let fitted = OverviewRenderGeometry.pictureRect(contentSize: CGSize(width: 400, height: 200), in: card)
        XCTAssertEqual(fitted, CGRect(x: 0, y: 50, width: 400, height: 200))
    }

    // MARK: A stream's content rectangle

    func testAStreamFillingItsBufferShowsAllOfIt() {
        XCTAssertEqual(
            OverviewPreviewFrame.contentsRect(
                contentRect: CGRect(x: 0, y: 0, width: 320, height: 200), scaleFactor: 2,
                pixelWidth: 640, pixelHeight: 400
            ),
            CGRect(x: 0, y: 0, width: 1, height: 1)
        )
        XCTAssertEqual(
            OverviewPreviewFrame.contentsRect(contentRect: nil, scaleFactor: 1, pixelWidth: 640, pixelHeight: 400),
            CGRect(x: 0, y: 0, width: 1, height: 1)
        )
    }

    /// Content in the top 360 of 400 rows (row 0 at the top) is the top of the layer's unit space: y from 0.1 to 1.
    /// Unflipped it selected the bottom rows, an empty strip under the window.
    func testContentAtTheTopOfTheBufferIsTheTopOfTheUnitSpace() throws {
        let rect = try XCTUnwrap(OverviewPreviewFrame.contentsRect(
            contentRect: CGRect(x: 0, y: 0, width: 640, height: 360), scaleFactor: 1, pixelWidth: 640, pixelHeight: 400
        ))
        XCTAssertEqual(rect.minY, 0.1, accuracy: 1e-9)
        XCTAssertEqual(rect.maxY, 1, accuracy: 1e-9)
        XCTAssertEqual(rect.width, 1, accuracy: 1e-9)
    }

    func testABufferWithNoContentHasNoPicture() {
        XCTAssertNil(OverviewPreviewFrame.contentsRect(
            contentRect: CGRect(x: 0, y: 0, width: 0, height: 0), scaleFactor: 1, pixelWidth: 640, pixelHeight: 400
        ))
    }
}
