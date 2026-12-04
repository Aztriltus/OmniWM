// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import QuartzCore
import XCTest

final class OverviewCardTransformTests: XCTestCase {
    private let slot = CGRect(x: 200, y: 150, width: 400, height: 250)

    func testTheRestingSlotIsTheIdentity() {
        XCTAssertTrue(CATransform3DIsIdentity(OverviewCardTransform.transform(from: slot, to: slot)))
    }

    /// The real window, twice the slot's size: a uniform scale and a translation take the card there.
    func testFromTheSlotToTheWindowAndBack() {
        let window = CGRect(x: 40, y: 100, width: 800, height: 500)
        let transform = OverviewCardTransform.transform(from: slot, to: window)
        XCTAssertEqual(transform.m11, 2, accuracy: 1e-12)
        XCTAssertEqual(transform.m22, 2, accuracy: 1e-12)
        assertRect(OverviewCardTransform.frame(of: slot, under: transform), window)
        let back = OverviewCardTransform.transform(from: slot, to: slot)
        assertRect(OverviewCardTransform.frame(of: slot, under: back), slot)
    }

    /// Every frame between the window and the slot, as the zoom passes through it, round-trips exactly.
    func testRoundTripsEveryInterpolatedFrame() {
        let window = CGRect(x: -300, y: 20, width: 1_200, height: 800)
        for step in 0 ... 10 {
            let t = CGFloat(step) / 10
            let frame = CGRect(
                x: window.minX + (slot.minX - window.minX) * t,
                y: window.minY + (slot.minY - window.minY) * t,
                width: window.width + (slot.width - window.width) * t,
                height: window.height + (slot.height - window.height) * t
            )
            let transform = OverviewCardTransform.transform(from: slot, to: frame)
            assertRect(OverviewCardTransform.frame(of: slot, under: transform), frame)
        }
    }

    /// The scale happens about the anchor point: with the anchor at the bottom-left corner that corner only moves by
    /// the translation, and the result is the same rectangle as with the anchor in the middle.
    func testTheAnchorPointMovesTheScaleCentreButNotTheResult() {
        let window = CGRect(x: 10, y: 20, width: 600, height: 300)
        let corner = CGPoint(x: 0, y: 0)
        let cornerTransform = OverviewCardTransform.transform(from: slot, to: window, anchorPoint: corner)
        XCTAssertEqual(cornerTransform.m41, window.minX - slot.minX, accuracy: 1e-12)
        XCTAssertEqual(cornerTransform.m42, window.minY - slot.minY, accuracy: 1e-12)
        assertRect(OverviewCardTransform.frame(of: slot, under: cornerTransform, anchorPoint: corner), window)
        XCTAssertEqual(OverviewCardTransform.position(for: slot, anchorPoint: corner), slot.origin)
        let centred = OverviewCardTransform.transform(from: slot, to: window)
        XCTAssertNotEqual(centred.m41, cornerTransform.m41)
        assertRect(OverviewCardTransform.frame(of: slot, under: centred), window)
    }

    /// In a flipped (y-down) superlayer the same rectangles map the same way: the maths is per axis.
    func testFlippedCoordinatesMapTheSameWay() {
        let height: CGFloat = 1_000
        func flipped(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
        }
        let window = CGRect(x: 0, y: 600, width: 800, height: 400)
        let transform = OverviewCardTransform.transform(from: flipped(slot), to: flipped(window))
        assertRect(OverviewCardTransform.frame(of: flipped(slot), under: transform), flipped(window))
        XCTAssertEqual(transform.m11, 2, accuracy: 1e-12)
        XCTAssertEqual(transform.m22, 1.6, accuracy: 1e-12)
    }

    /// A window of another shape (a parked or tabbed window) stretches the card on one axis only.
    func testNonUniformScale() {
        let window = CGRect(x: 0, y: 0, width: 400, height: 750)
        let transform = OverviewCardTransform.transform(from: slot, to: window)
        XCTAssertEqual(transform.m11, 1, accuracy: 1e-12)
        XCTAssertEqual(transform.m22, 3, accuracy: 1e-12)
        assertRect(OverviewCardTransform.frame(of: slot, under: transform), window)
    }

    func testAnEmptySlotCannotCarryATransform() {
        XCTAssertFalse(OverviewCardTransform.canLayOut(.zero))
        XCTAssertFalse(OverviewCardTransform.canLayOut(.null))
        XCTAssertFalse(OverviewCardTransform.canLayOut(CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 10)))
        XCTAssertTrue(CATransform3DIsIdentity(OverviewCardTransform.transform(from: .zero, to: slot)))
        XCTAssertTrue(OverviewCardTransform.canLayOut(slot))
    }

    /// A window with no frame yet (parked with none recorded) shrinks the card to nothing, not to a broken matrix.
    func testAnEmptyTargetCollapsesTheCard() {
        let transform = OverviewCardTransform.transform(from: slot, to: CGRect(x: 50, y: 60, width: 0, height: 0))
        let frame = OverviewCardTransform.frame(of: slot, under: transform)
        XCTAssertEqual(frame.width, 0, accuracy: 1e-12)
        XCTAssertEqual(frame.height, 0, accuracy: 1e-12)
        XCTAssertEqual(frame.minX, 50, accuracy: 1e-12)
    }

    private func assertRect(_ actual: CGRect, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 1e-9, file: file, line: line)
    }
}
