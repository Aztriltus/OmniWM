// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The rule that fits the whole strip into Overview: every column in view, in order, at one scale, wrapped onto lines.
final class OverviewFitLayoutTests: XCTestCase {
    private typealias Fit = OverviewFitLayout

    /// A MacBook Pro 14" screen in points, below its notch, and a 4K screen at native size.
    private let laptop = (screen: CGSize(width: 1_512, height: 982), area: Fit.area(
        in: CGRect(x: 0, y: 0, width: 1_512, height: 982), topInset: 32
    ))
    private let large = (screen: CGSize(width: 3_840, height: 2_160), area: Fit.area(
        in: CGRect(x: 0, y: 0, width: 3_840, height: 2_160)
    ))

    /// `count` columns of mixed widths (thirds, halves, two thirds, full) as tall as the screen's working area.
    private func columns(_ count: Int, screen: CGSize) -> [CGSize] {
        let shares: [CGFloat] = [1.0 / 3, 1.0 / 2, 2.0 / 3, 1, 1.0 / 2, 1.0 / 3, 1.0 / 2]
        return (0 ..< count).map { CGSize(width: screen.width * shares[$0 % shares.count], height: screen.height - 40) }
    }

    /// Whether the strip fits on any number of lines at `scale`: greedy wrapping uses the fewest lines a scale allows.
    private func fits(_ sizes: [CGSize], at scale: CGFloat, in area: CGRect) -> Bool {
        let lineHeight = (sizes.map(\.height).max() ?? 0) * scale
        var lines = 1
        var width: CGFloat = 0
        for size in sizes {
            let next = size.width * scale
            if next > area.width { return false }
            if width > 0, width + Fit.columnGap + next > area.width {
                lines += 1
                width = next
            } else {
                width += (width > 0 ? Fit.columnGap : 0) + next
            }
        }
        return CGFloat(lines) * lineHeight + CGFloat(lines - 1) * Fit.lineGap <= area.height
    }

    private func assertWellFormed(
        _ fit: Fit.Result,
        _ sizes: [CGSize],
        in area: CGRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(fit.slots.count, sizes.count, file: file, line: line)
        XCTAssertEqual(fit.lines.flatMap { Array($0) }, Array(sizes.indices), "order", file: file, line: line)
        XCTAssertLessThanOrEqual(fit.scale, Fit.maximumScale, file: file, line: line)
        for (index, slot) in fit.slots.enumerated() {
            XCTAssertTrue(area.insetBy(dx: -0.5, dy: -0.5).contains(slot), "slot \(index) \(slot)", file: file, line: line)
            // One scale for every card, and each keeps its column's proportions.
            XCTAssertEqual(slot.width, sizes[index].width * fit.scale, accuracy: 0.001, file: file, line: line)
            XCTAssertEqual(slot.height, sizes[index].height * fit.scale, accuracy: 0.001, file: file, line: line)
            for other in fit.slots.indices where other > index {
                XCTAssertFalse(slot.insetBy(dx: 0.5, dy: 0.5).intersects(fit.slots[other]), file: file, line: line)
            }
        }
        for (lineIndex, range) in fit.lines.enumerated() {
            let slots = range.map { fit.slots[$0] }
            for (left, right) in zip(slots, slots.dropFirst()) {
                XCTAssertEqual(right.minX - left.maxX, Fit.columnGap, accuracy: 0.001, file: file, line: line)
            }
            // Lines are centred across the area, and each is below the one before.
            let lineFrame = slots.reduce(CGRect.null) { $0.union($1) }
            XCTAssertEqual(lineFrame.midX, area.midX, accuracy: 0.001, file: file, line: line)
            if lineIndex > 0 {
                XCTAssertLessThan(lineFrame.maxY, fit.lineFrames[lineIndex - 1].minY, file: file, line: line)
            }
        }
        // The block of lines is centred down the area.
        let block = fit.lineFrames.reduce(CGRect.null) { $0.union($1) }
        XCTAssertEqual(block.midY, area.midY, accuracy: 0.001, file: file, line: line)
    }

    func testEveryStripFitsInsideTheAreaAtOneScaleInOrder() {
        for target in [laptop, large] {
            for count in [1, 3, 8, 15, 30] {
                let sizes = columns(count, screen: target.screen)
                assertWellFormed(Fit.fit(sizes, in: target.area), sizes, in: target.area)
            }
        }
    }

    func testLineCountsGrowWithTheStrip() {
        let laptopLines = [1, 3, 8, 15, 30].map { Fit.fit(columns($0, screen: laptop.screen), in: laptop.area).lines.count }
        let largeLines = [1, 3, 8, 15, 30].map { Fit.fit(columns($0, screen: large.screen), in: large.area).lines.count }
        XCTAssertEqual(laptopLines, [1, 1, 2, 3, 4])
        XCTAssertEqual(largeLines, [1, 1, 2, 3, 4])
    }

    /// No other wrapping fits a larger scale: past the chosen scale (and below the cap) nothing fits at all.
    func testTheChosenScaleIsTheLargestThatFits() {
        for target in [laptop, large] {
            for count in [3, 5, 8, 11, 15, 22, 30] {
                let sizes = columns(count, screen: target.screen)
                let fit = Fit.fit(sizes, in: target.area)
                XCTAssertTrue(fits(sizes, at: fit.scale * 0.999, in: target.area), "\(count)")
                if fit.scale < Fit.maximumScale {
                    XCTAssertFalse(fits(sizes, at: fit.scale * (1 + Fit.tieTolerance * 2), in: target.area), "\(count)")
                }
            }
        }
    }

    func testANearlyEmptyStripIsCappedAtSixtyPercent() {
        let one = Fit.fit([CGSize(width: 500, height: 400)], in: large.area)
        XCTAssertEqual(one.scale, Fit.maximumScale, accuracy: 0.0001)
        XCTAssertEqual(one.slots.first?.size, CGSize(width: 300, height: 240))
        XCTAssertEqual(one.lines.count, 1)
    }

    /// When fewer and more lines give the same scale (both at the cap here), the fewer win.
    func testOnATieTheFewerLinesWin() {
        let sizes = [CGSize(width: 400, height: 300), CGSize(width: 400, height: 300)]
        XCTAssertEqual(Fit.best(sizes, lineCount: 1, in: large.area)?.scale, Fit.maximumScale)
        XCTAssertEqual(Fit.best(sizes, lineCount: 2, in: large.area)?.scale, Fit.maximumScale)
        XCTAssertEqual(Fit.fit(sizes, in: large.area).lines.count, 1)
    }

    /// Adding one column changes the line count only when the old count can no longer hold the strip as well as the
    /// new one does, and never takes a line away.
    func testAddingAColumnChangesTheLineCountOnlyWhenNeeded() {
        for target in [laptop, large] {
            var previous = Fit.fit(columns(1, screen: target.screen), in: target.area)
            for count in 2 ... 30 {
                let sizes = columns(count, screen: target.screen)
                let next = Fit.fit(sizes, in: target.area)
                XCTAssertGreaterThanOrEqual(next.lines.count, previous.lines.count, "\(count)")
                if next.lines.count != previous.lines.count {
                    let kept = Fit.best(sizes, lineCount: previous.lines.count, in: target.area)?.scale ?? 0
                    XCTAssertGreaterThan(next.scale, kept * (1 + Fit.tieTolerance), "\(count)")
                }
                previous = next
            }
        }
    }

    func testDegenerateInputLaysOutNothing() {
        XCTAssertEqual(Fit.fit([], in: laptop.area), .empty)
        XCTAssertEqual(Fit.fit([CGSize(width: 0, height: 10)], in: laptop.area), .empty)
        XCTAssertEqual(Fit.fit([CGSize(width: 10, height: 10)], in: .zero), .empty)
    }

    func testWindowsAreDrawnWhereTheySitInTheirColumn() {
        let column = CGRect(x: 2_000, y: 20, width: 600, height: 900)
        let slot = CGRect(x: 100, y: 50, width: 300, height: 450)
        let lower = Fit.map(CGRect(x: 2_000, y: 20, width: 600, height: 445), from: column, to: slot, scale: 0.5)
        XCTAssertEqual(lower, CGRect(x: 100, y: 50, width: 300, height: 222.5))
    }
}

/// Which cards show their window at full strength.
final class OverviewCardEmphasisTests: XCTestCase {
    private let card = WindowHandle(id: WindowToken(pid: 3, windowId: 1))
    private let other = WindowHandle(id: WindowToken(pid: 3, windowId: 2))

    func testHoveredSelectedAndDraggedCardsAreActiveAndTheRestRest() {
        XCTAssertEqual(OverviewCardEmphasis.of(card, hovered: card, selected: nil, dragged: nil), .active)
        XCTAssertEqual(OverviewCardEmphasis.of(card, hovered: nil, selected: card, dragged: nil), .active)
        XCTAssertEqual(OverviewCardEmphasis.of(card, hovered: nil, selected: nil, dragged: card), .active)
        XCTAssertEqual(OverviewCardEmphasis.of(card, hovered: other, selected: other, dragged: other), .resting)
        XCTAssertEqual(OverviewCardEmphasis.of(card, hovered: nil, selected: nil, dragged: nil), .resting)
    }

    func testARestingCardDarkensItsPictureUnderALargeIcon() {
        let rest = OverviewCardEmphasis.resting.appearance(progress: 1)
        XCTAssertEqual(rest.scrimOpacity, OverviewCardEmphasis.restingScrimOpacity)
        XCTAssertGreaterThan(rest.scrimOpacity, 0.3)
        XCTAssertLessThan(rest.scrimOpacity, 0.6)
        XCTAssertEqual(rest.iconOpacity, 1)
        XCTAssertEqual(rest.titleOpacity, 0)
        let active = OverviewCardEmphasis.active.appearance(progress: 1)
        XCTAssertEqual(active.scrimOpacity, 0)
        XCTAssertEqual(active.iconOpacity, 0)
        XCTAssertEqual(active.titleOpacity, 1)
        XCTAssertLessThan(active.iconScale, 1)
    }

    /// On the window (zoom progress 0) a card looks like the window itself: nothing pops as the zoom starts.
    func testOnTheWindowNothingIsFadedOrBadged() {
        let start = OverviewCardEmphasis.resting.appearance(progress: 0)
        XCTAssertEqual(start.scrimOpacity, 0)
        XCTAssertEqual(start.iconOpacity, 0)
        let halfway = OverviewCardEmphasis.resting.appearance(progress: 0.5)
        XCTAssertEqual(halfway.scrimOpacity, OverviewCardEmphasis.restingScrimOpacity / 2, accuracy: 0.0001)
        XCTAssertEqual(OverviewCardEmphasis.active.appearance(progress: 0).titleOpacity, 0)
    }

    func testTheIconIsAThirdOfTheShorterSideWithinItsBounds() {
        XCTAssertEqual(OverviewCardEmphasis.iconSide(for: CGSize(width: 400, height: 200)), 70)
        XCTAssertEqual(OverviewCardEmphasis.iconSide(for: CGSize(width: 60, height: 40)), 32)
        XCTAssertEqual(OverviewCardEmphasis.iconSide(for: CGSize(width: 1_600, height: 900)), 128)
    }
}

/// The tabs of a tabbed column as small icons along the top of its card.
final class OverviewTabStripTests: XCTestCase {
    private let tabs = (1 ... 3).map { WindowHandle(id: WindowToken(pid: 5, windowId: $0)) }

    func testIconsSitCentredAlongTheTopOfTheCardAndPickTheirTab() throws {
        let card = CGRect(x: 100, y: 100, width: 300, height: 200)
        let strip = try XCTUnwrap(OverviewTabStrip(handle: tabs[0], members: tabs, card: card))
        XCTAssertEqual(strip.icons.map(\.handle), tabs)
        XCTAssertEqual(strip.frame.midX, card.midX, accuracy: 0.5)
        XCTAssertEqual(strip.frame.maxY, card.maxY - OverviewTabStrip.topInset, accuracy: 0.5)
        XCTAssertTrue(card.contains(strip.frame))
        for icon in strip.icons {
            XCTAssertEqual(strip.tab(at: CGPoint(x: icon.frame.midX, y: icon.frame.midY)), icon.handle)
        }
        XCTAssertNil(strip.tab(at: CGPoint(x: card.midX, y: card.midY)))
    }

    func testNarrowCardsShrinkTheIconsAndTooNarrowOnesShowNone() throws {
        let narrow = try XCTUnwrap(OverviewTabStrip(
            handle: tabs[0], members: tabs, card: CGRect(x: 0, y: 0, width: 70, height: 100)
        ))
        XCTAssertLessThan(narrow.icons[0].frame.width, OverviewTabStrip.iconSize)
        XCTAssertGreaterThanOrEqual(narrow.icons[0].frame.width, OverviewTabStrip.minimumIconSize)
        XCTAssertNil(OverviewTabStrip(handle: tabs[0], members: tabs, card: CGRect(x: 0, y: 0, width: 40, height: 100)))
        XCTAssertNil(OverviewTabStrip(handle: tabs[0], members: [tabs[0]], card: CGRect(x: 0, y: 0, width: 300, height: 200)))
    }
}
