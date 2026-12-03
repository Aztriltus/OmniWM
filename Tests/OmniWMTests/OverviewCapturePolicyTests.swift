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
        XCTAssertEqual(pixels, Pixels(width: 640, height: 384))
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
            Pixels(width: 128, height: 64)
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

    func testHotPicturesRunAtTheDisplayRateAndTheRestAtTwenty() {
        XCTAssertEqual(Policy.framesPerSecond(heat: .hot, displayRefreshRate: 120, underMemoryPressure: false), 120)
        XCTAssertEqual(Policy.framesPerSecond(heat: .hot, displayRefreshRate: 60, underMemoryPressure: false), 60)
        XCTAssertEqual(Policy.framesPerSecond(heat: .resting, displayRefreshRate: 120, underMemoryPressure: false), 20)
        XCTAssertEqual(Policy.framesPerSecond(heat: .resting, displayRefreshRate: 0, underMemoryPressure: false), 20)
    }

    func testMemoryPressureSlowsEveryPicture() {
        XCTAssertEqual(Policy.framesPerSecond(heat: .hot, displayRefreshRate: 120, underMemoryPressure: true), 30)
        XCTAssertEqual(Policy.framesPerSecond(heat: .resting, displayRefreshRate: 120, underMemoryPressure: true), 10)
    }

    func testBudgetHoldsEightScreensWithinItsFloorAndCeiling() {
        let mebibyte = 1_024 * 1_024
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 1_440, height: 900)), 256 * mebibyte)
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 3_840, height: 2_160)), 256 * mebibyte)
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 5_120, height: 2_880)), 5_120 * 2_880 * 4 * 8)
        XCTAssertEqual(Policy.budgetBytes(displayPixels: Pixels(width: 8_192, height: 4_608)), 1_024 * mebibyte)
    }
}
