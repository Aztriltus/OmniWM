// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Fullscreen and full-width toggles at the engine: what the window does while in, and that leaving puts the
/// previous width and position back.
@MainActor
final class StripFullscreenToggleTests: XCTestCase {
    private let third: CGFloat = 1.0 / 3

    /// Five columns of a third, scrolled so the fourth is the one in focus.
    private func scrolledStrip() -> StripFixture {
        let fixture = StripFixture(shares: Array(repeating: 1.0 / 3, count: 5))
        fixture.focus(4)
        return fixture
    }

    private func toggleFullscreen(_ number: Int, in fixture: StripFixture) {
        fixture.engine.toggleFullscreen(fixture.window(number), motion: .disabled, state: &fixture.state)
    }

    private func toggleFullWidth(_ number: Int, in fixture: StripFixture) {
        fixture.engine.toggleContainerFullPrimarySpan(
            fixture.column(of: number), context: fixture.context, state: &fixture.state
        )
    }

    // MARK: Fullscreen

    func testAFullscreenWindowCoversTheWholeScreenWithNoGaps() {
        let fixture = scrolledStrip()

        toggleFullscreen(4, in: fixture)

        XCTAssertEqual(fixture.window(4).sizingMode, .fullscreen)
        XCTAssertEqual(fixture.frames()[4], fixture.frame)
    }

    func testLeavingFullscreenPutsEveryWindowBackWhereItWas() {
        let fixture = scrolledStrip()
        let before = fixture.frames()

        toggleFullscreen(4, in: fixture)
        toggleFullscreen(4, in: fixture)

        XCTAssertEqual(fixture.window(4).sizingMode, .normal)
        XCTAssertEqual(fixture.frames(), before)
    }

    func testLeavingFullscreenBringsBackTheScrollPositionTheStripHadOnEntering() {
        let fixture = scrolledStrip()
        let activeColumn = fixture.state.activeColumnIndex
        let offset = fixture.state.viewOffset

        toggleFullscreen(4, in: fixture)
        XCTAssertEqual(fixture.state.viewOffsetToRestore, offset, "the position is remembered while fullscreen")
        toggleFullscreen(4, in: fixture)

        XCTAssertEqual(fixture.state.activeColumnIndex, activeColumn)
        XCTAssertEqual(fixture.state.viewOffset, offset)
        XCTAssertNil(fixture.state.viewOffsetToRestore, "nothing is left over to restore")
    }

    func testLeavingFullscreenRestoresThePositionEvenIfTheStripWasScrolledMeanwhile() {
        let fixture = scrolledStrip()
        let offset = fixture.state.viewOffset
        toggleFullscreen(4, in: fixture)

        fixture.state.jumpOffset(to: offset - 400)
        toggleFullscreen(4, in: fixture)

        XCTAssertEqual(fixture.state.viewOffset, offset)
    }

    func testFullscreenNeverChangesTheColumnsWidth() {
        let fixture = scrolledStrip()

        toggleFullscreen(4, in: fixture)

        XCTAssertEqual(fixture.column(of: 4).width, .proportion(third))
        toggleFullscreen(4, in: fixture)
        XCTAssertEqual(fixture.column(of: 4).width, .proportion(third))
    }

    func testAWindowsHeightComesBackAfterFullscreen() {
        let fixture = scrolledStrip()
        fixture.window(4).height = .auto(weight: 2)

        toggleFullscreen(4, in: fixture)
        toggleFullscreen(4, in: fixture)

        XCTAssertEqual(fixture.window(4).height, .auto(weight: 2))
        XCTAssertNil(fixture.window(4).savedHeight)
    }

    func testFullscreenOnOneWindowLeavesTheOthersNormal() {
        let fixture = scrolledStrip()

        toggleFullscreen(4, in: fixture)

        for number in [1, 2, 3, 5] {
            XCTAssertEqual(fixture.window(number).sizingMode, .normal, "window \(number)")
        }
    }

    // MARK: Full width

    func testFullWidthFillsTheScreenBetweenItsGaps() {
        let fixture = scrolledStrip()

        toggleFullWidth(4, in: fixture)
        fixture.focus(4)

        XCTAssertTrue(fixture.column(of: 4).isFullWidth)
        let frame = fixture.frames()[4]
        XCTAssertEqual(frame?.width ?? 0, fixture.frame.width - 2 * FixedSettings.innerGap, accuracy: 1)
    }

    func testTogglingFullWidthTwiceBringsBackTheWidthAndTheFrames() {
        let fixture = scrolledStrip()
        let before = fixture.frames()
        let offset = fixture.state.viewOffset

        toggleFullWidth(4, in: fixture)
        toggleFullWidth(4, in: fixture)

        XCTAssertFalse(fixture.column(of: 4).isFullWidth)
        XCTAssertEqual(fixture.column(of: 4).width, .proportion(third))
        XCTAssertEqual(fixture.state.viewOffset, offset)
        XCTAssertEqual(fixture.frames(), before)
    }

    func testFullWidthRemembersTheWidthItLeftWhateverThatWas() {
        for share in [1.0 / 3, 0.5, 2.0 / 3] {
            let fixture = StripFixture(shares: [share, 0.5, 0.5])
            fixture.column(of: 1).width = .proportion(share)

            toggleFullWidth(1, in: fixture)
            toggleFullWidth(1, in: fixture)

            XCTAssertEqual(fixture.column(of: 1).width, .proportion(share), "from \(share)")
        }
    }

    func testFullWidthIsOneUndoStepAndUndoPutsTheWidthBack() {
        let fixture = scrolledStrip()
        let before = fixture.snapshot()

        toggleFullWidth(4, in: fixture)
        fixture.engine.recordLayoutChange(in: fixture.workspaceId, since: before)
        XCTAssertNotNil(fixture.engine.stepLayoutHistory(.undo, in: fixture.workspaceId, focused: nil))

        XCTAssertFalse(fixture.column(of: 4).isFullWidth)
        XCTAssertEqual(fixture.column(of: 4).width, .proportion(third))
        XCTAssertNil(fixture.engine.stepLayoutHistory(.undo, in: fixture.workspaceId, focused: nil))
    }
}
