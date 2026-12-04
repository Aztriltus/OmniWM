// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class OverviewCapturePolicyTests: XCTestCase {
    private typealias Policy = OverviewCapturePolicy
    private typealias Pixels = OverviewCapturePolicy.PixelSize

    func testRequestsTheDrawnSizeTimesTheBackingScaleRoundedUpToTheStep() {
        let pixels = Policy.requestedPixels(
            drawnSize: CGSize(width: 300, height: 190), backingScale: 2, windowSize: CGSize(width: 1_600, height: 1_000)
        )
        XCTAssertEqual(pixels, Pixels(width: 640, height: 400))
    }

    /// The owner's report of 2026-12-04: every card had an empty strip under its picture, and the picture jumped
    /// when the display crop gave way to a still or a stream. Rounding the two sides to the 64-pixel step
    /// separately gave pictures of another shape than the window, which ScreenCaptureKit letterboxes. Every request
    /// keeps the window's shape to within one pixel, at every size a card is drawn.
    func testEveryRequestKeepsTheWindowsShape() {
        let windows = [
            CGSize(width: 1_148, height: 1_076), CGSize(width: 859, height: 1_076), CGSize(width: 1_724, height: 1_076),
            CGSize(width: 740, height: 625), CGSize(width: 1_600, height: 1_000), CGSize(width: 333, height: 1_076)
        ]
        for window in windows {
            for cardScale in stride(from: CGFloat(0.05), through: 1.0, by: 0.0137) {
                for backing: CGFloat in [1, 2] {
                    let drawn = CGSize(width: window.width * cardScale, height: window.height * cardScale)
                    let pixels = Policy.requestedPixels(drawnSize: drawn, backingScale: backing, windowSize: window)
                    // The window's shape, to the rounding of each side to a whole pixel.
                    let aspect = CGFloat(pixels.width) / CGFloat(pixels.height)
                    let windowAspect = window.width / window.height
                    let rounding = 0.5 / CGFloat(pixels.width) + 0.5 / CGFloat(pixels.height)
                    XCTAssertLessThanOrEqual(
                        abs(aspect / windowAspect - 1), rounding + 1e-9,
                        "\(window) at \(cardScale) x\(backing): \(pixels)"
                    )
                    // Never fewer pixels than drawn, never more than the window has.
                    XCTAssertGreaterThanOrEqual(CGFloat(pixels.width) + 1, min(drawn.width * backing, window.width * backing))
                    XCTAssertLessThanOrEqual(CGFloat(pixels.width), (window.width * backing).rounded() + 1)
                }
            }
        }
    }

    func testNeverRequestsMorePixelsThanTheWindowHas() {
        let full = Policy.requestedPixels(
            drawnSize: CGSize(width: 1_500, height: 980), backingScale: 2, windowSize: CGSize(width: 1_500, height: 980)
        )
        XCTAssertEqual(full, Pixels(width: 3_000, height: 1_960))
        let enlarged = Policy.requestedPixels(
            drawnSize: CGSize(width: 2_000, height: 1_300), backingScale: 2, windowSize: CGSize(width: 1_500, height: 980)
        )
        XCTAssertEqual(enlarged, full)
    }

    func testAOneXDisplayAndDegenerateSizesStillRequestAPicture() {
        XCTAssertEqual(
            Policy.requestedPixels(
                drawnSize: CGSize(width: 100, height: 64), backingScale: 1, windowSize: CGSize(width: 800, height: 600)
            ),
            Pixels(width: 128, height: 96)
        )
        let tiny = Policy.requestedPixels(drawnSize: .zero, backingScale: .nan, windowSize: .zero)
        XCTAssertEqual(tiny, Pixels(width: 1, height: 1))
    }

    func testReRequestsOnlyWhenTheCardOutgrowsOrFarUndershootsTheCapture() {
        let current = Pixels(width: 640, height: 384)
        XCTAssertFalse(Policy.needsReRequest(current: current, wanted: Pixels(width: 704, height: 384)))
        XCTAssertTrue(Policy.needsReRequest(current: current, wanted: Pixels(width: 768, height: 384)))
        XCTAssertTrue(Policy.needsReRequest(current: current, wanted: Pixels(width: 640, height: 448)))
        XCTAssertFalse(Policy.needsReRequest(current: current, wanted: Pixels(width: 384, height: 256)))
        XCTAssertTrue(Policy.needsReRequest(current: current, wanted: Pixels(width: 256, height: 128)))
    }

    func testHotPicturesRunAtTheDisplayRateAndTheRestAtTen() {
        XCTAssertEqual(Policy.framesPerSecond(heat: .hot, displayRefreshRate: 120, underMemoryPressure: false), 120)
        XCTAssertEqual(Policy.framesPerSecond(heat: .hot, displayRefreshRate: 60, underMemoryPressure: false), 60)
        XCTAssertEqual(Policy.framesPerSecond(heat: .resting, displayRefreshRate: 120, underMemoryPressure: false), 10)
        XCTAssertEqual(Policy.framesPerSecond(heat: .resting, displayRefreshRate: 0, underMemoryPressure: false), 10)
    }

    func testMemoryPressureSlowsEveryPicture() {
        XCTAssertEqual(Policy.framesPerSecond(heat: .hot, displayRefreshRate: 120, underMemoryPressure: true), 30)
        XCTAssertEqual(Policy.framesPerSecond(heat: .resting, displayRefreshRate: 120, underMemoryPressure: true), 5)
    }

    /// A resting card is a faded picture under a large icon: one pixel per point. A hot card gets the backing scale.
    func testRestingCardsAreCapturedAtOnePixelPerPointAndHotOnesAtTheBackingScale() {
        XCTAssertEqual(Policy.pixelsPerPoint(heat: .resting, backingScale: 2), 1)
        XCTAssertEqual(Policy.pixelsPerPoint(heat: .hot, backingScale: 2), 2)
        XCTAssertEqual(Policy.pixelsPerPoint(heat: .resting, backingScale: 1), 1)
        XCTAssertEqual(Policy.pixelsPerPoint(heat: .hot, backingScale: .nan), 1)
        let card = CGSize(width: 300, height: 190)
        let window = CGSize(width: 1_600, height: 1_000)
        let resting = Policy.requestedPixels(
            drawnSize: card, backingScale: Policy.pixelsPerPoint(heat: .resting, backingScale: 2), windowSize: window
        )
        let hot = Policy.requestedPixels(
            drawnSize: card, backingScale: Policy.pixelsPerPoint(heat: .hot, backingScale: 2), windowSize: window
        )
        XCTAssertEqual(resting, Pixels(width: 320, height: 200))
        XCTAssertEqual(hot, Pixels(width: 640, height: 400))
        XCTAssertLessThan(resting.bytes * 3, hot.bytes)
    }

    func testBudgetHoldsEightScreensWithinItsFloorAndCeiling() {
        let mebibyte = 1_024 * 1_024
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 1_440, height: 900)), 256 * mebibyte)
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 3_840, height: 2_160)), 256 * mebibyte)
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 5_120, height: 2_880)), 5_120 * 2_880 * 4 * 8)
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 8_192, height: 4_608)), 1_024 * mebibyte)
    }
}
