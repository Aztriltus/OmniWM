// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The resting-place policy on a 1736 pt screen with a 6 pt gap: the desktop tile at 1/2 first, then columns at 1/3,
/// 2/3, full width and 1/2. A share s of the screen is (1736 - 6) * s - 6 points wide.
final class StripRestTests: XCTestCase {
    private let viewSpan: CGFloat = 1736
    private let gap: CGFloat = 6

    private func width(_ share: CGFloat) -> CGFloat {
        (viewSpan - gap) * share - gap
    }

    private func strip(_ shares: [CGFloat]) -> StripRest.Strip {
        var position: CGFloat = 0
        var columns: [StripRest.Column] = []
        for share in shares {
            columns.append(StripRest.Column(position: position, span: width(share)))
            position += width(share) + gap
        }
        return StripRest.Strip(columns: columns, viewSpan: viewSpan, gap: gap)
    }

    /// Tile 1/2 at 0, A 1/3 at 865, B 2/3 at 1441.67, C full at 2595, D 1/2 at 4325.
    private var standard: StripRest.Strip {
        strip([1.0 / 2, 1.0 / 3, 2.0 / 3, 1, 1.0 / 2])
    }

    private func starts(_ index: Int, in strip: StripRest.Strip) -> [CGFloat] {
        StripRest.places(of: index, in: strip).map(\.viewStart)
    }

    private func assertStarts(
        _ actual: [CGFloat], _ expected: [CGFloat], file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, "\(actual)", file: file, line: line)
        for (value, wanted) in zip(actual, expected) {
            XCTAssertEqual(value, wanted, accuracy: 0.01, file: file, line: line)
        }
    }

    // MARK: Resting places

    func testANarrowColumnRestsFlushLeftCentredOrFlushRight() {
        let strip = standard
        assertStarts(starts(0, in: strip), [-6, -438.5, -871])
        assertStarts(starts(1, in: strip), [859, 282.333, -294.333])
        assertStarts(starts(2, in: strip), [1435.667, 1147.333, 859])
        assertStarts(starts(4, in: strip), [4319, 3886.5, 3454])
        XCTAssertEqual(StripRest.places(of: 1, in: strip).map(\.kind), [.leading, .centred, .trailing])
    }

    func testAFullWidthColumnHasOnePlace() {
        let strip = standard
        assertStarts(starts(3, in: strip), [2589])
        for kind in [StripRest.Kind.leading, .centred, .trailing] {
            XCTAssertEqual(StripRest.viewStart(kind, of: 3, in: strip) ?? .nan, 2589, accuracy: 0.01)
        }
        XCTAssertNil(StripRest.viewStart(.free, of: 3, in: strip))
    }

    func testPlacesWithinAPointCollapseIntoOne() {
        // 1723 pt: flush left, centred and flush right are 6, 6.5 and 7 pt before it.
        let nearlyFull = StripRest.Strip(
            columns: [StripRest.Column(position: 0, span: 1723)], viewSpan: viewSpan, gap: gap
        )
        assertStarts(starts(0, in: nearlyFull), [-6])
        // 1700 pt: 6, 18 and 30 pt before it stay three.
        let wide = StripRest.Strip(columns: [StripRest.Column(position: 0, span: 1700)], viewSpan: viewSpan, gap: gap)
        assertStarts(starts(0, in: wide), [-6, -18, -30])
    }

    func testAColumnTheScreenFramesOnItsOwnHasItsOnePlace() {
        let fullscreen = StripRest.Strip(
            columns: [
                StripRest.Column(position: 0, span: 859),
                StripRest.Column(position: 865, span: 1736, fixedStart: 865)
            ],
            viewSpan: viewSpan, gap: gap
        )
        assertStarts(starts(1, in: fullscreen), [865])
    }

    func testTheKindAtAViewStartIsFoundWithinHalfAPoint() {
        let strip = standard
        XCTAssertEqual(StripRest.kind(at: 282.6, of: 1, in: strip), .centred)
        XCTAssertEqual(StripRest.kind(at: 283, of: 1, in: strip), .free)
        XCTAssertEqual(StripRest.kind(at: -871, of: 0, in: strip), .trailing)
        XCTAssertEqual(StripRest.kind(at: 2589, of: 3, in: strip), .leading)
    }

    // MARK: Limits

    func testTheLimitsRunFromTheFirstColumnCentredToTheLastColumnCentred() throws {
        let limits = try XCTUnwrap(StripRest.limits(of: standard))
        XCTAssertEqual(limits.lowerBound, -438.5, accuracy: 0.01)
        XCTAssertEqual(limits.upperBound, 3886.5, accuracy: 0.01)
    }

    func testAFullWidthEndColumnLimitsTheStripAtItsOnePlace() throws {
        let limits = try XCTUnwrap(StripRest.limits(of: strip([1, 1.0 / 2, 1])))
        XCTAssertEqual(limits.lowerBound, -6, accuracy: 0.01)
        XCTAssertEqual(limits.upperBound, 1730 + 865 - 6, accuracy: 0.01)
    }

    func testAShortStripStillAllowsBothEndsCentred() throws {
        let limits = try XCTUnwrap(StripRest.limits(of: strip([1.0 / 2, 1.0 / 3])))
        XCTAssertEqual(limits.lowerBound, -438.5, accuracy: 0.01)
        XCTAssertEqual(limits.upperBound, 282.333, accuracy: 0.01)
    }

    func testDriftKeepsTheEndColumnsCentresEitherSideOfTheScreensCentre() {
        let allowed = StripRest.allowedDrift(first: 100 ... 300, last: 1500 ... 1900, screen: 0 ... 1736)
        XCTAssertEqual(allowed.lowerBound, 200 - 868)
        XCTAssertEqual(allowed.upperBound, 1700 - 868)
    }

    // MARK: Drags

    func testADragSettlesOnTheNearestPlaceOfAnyColumn() throws {
        let strip = standard
        let cases: [(start: CGFloat, column: Int, kind: StripRest.Kind)] = [
            (0, 0, .leading),
            (-400, 0, .centred),
            (-280, 1, .trailing),
            (300, 1, .centred),
            (1100, 2, .centred),
            (1400, 2, .leading),
            (2400, 3, .leading),
            (3500, 4, .trailing),
            (3800, 4, .centred)
        ]
        for testCase in cases {
            let place = try XCTUnwrap(StripRest.nearestPlace(to: testCase.start, in: strip), "\(testCase)")
            XCTAssertEqual(place.column, testCase.column, "\(testCase)")
            XCTAssertEqual(place.kind, testCase.kind, "\(testCase)")
        }
    }

    func testTwoColumnsSharingAPlaceSettleOnIt() throws {
        // B flush right is A flush left.
        let place = try XCTUnwrap(StripRest.nearestPlace(to: 900, in: standard))
        XCTAssertEqual(place.viewStart, 859, accuracy: 0.01)
    }

    func testADragNeverRestsBeyondTheLimits() throws {
        let strip = standard
        let before = try XCTUnwrap(StripRest.nearestPlace(to: -5000, in: strip))
        XCTAssertEqual(before.column, 0)
        XCTAssertEqual(before.kind, .centred)
        let after = try XCTUnwrap(StripRest.nearestPlace(to: 9000, in: strip))
        XCTAssertEqual(after.column, 4)
        XCTAssertEqual(after.kind, .centred)
        // D flush left (4319) lies past the limits: a drag released on it goes to D centred.
        XCTAssertEqual(try XCTUnwrap(StripRest.nearestPlace(to: 4319, in: strip)).viewStart, 3886.5, accuracy: 0.01)
        // The tile flush right (-871) likewise.
        XCTAssertEqual(try XCTUnwrap(StripRest.nearestPlace(to: -871, in: strip)).viewStart, -438.5, accuracy: 0.01)
    }

    // MARK: Flicks

    func testAFlickIsFastAndShort() {
        XCTAssertEqual(StripRest.flickDirection(of: .init(velocity: 700, duration: 0.2)), 1)
        XCTAssertEqual(StripRest.flickDirection(of: .init(velocity: -3000, duration: 0.1)), -1)
        XCTAssertEqual(StripRest.flickDirection(of: .init(velocity: 20000, duration: 0.35)), 1)
        XCTAssertEqual(StripRest.flickDirection(of: .init(velocity: 600, duration: 0.35)), 1)
        XCTAssertNil(StripRest.flickDirection(of: .init(velocity: 599, duration: 0.1)))
        XCTAssertNil(StripRest.flickDirection(of: .init(velocity: 5000, duration: 0.36)))
        XCTAssertNil(StripRest.flickDirection(of: .init(velocity: 0, duration: 0.05)))
        XCTAssertNil(StripRest.flickDirection(of: .init(velocity: .nan, duration: 0.1)))
    }

    func testAFlickMovesExactlyOneColumnAndLandsItFlushLeft() throws {
        let strip = standard
        let leading: [CGFloat] = [-6, 859, 1435.667, 2589, 4319]
        for active in 0 ..< 4 {
            let place = try XCTUnwrap(StripRest.flickTarget(from: active, direction: 1, in: strip))
            XCTAssertEqual(place.column, active + 1)
            XCTAssertEqual(place.viewStart, leading[active + 1], accuracy: 0.01)
            XCTAssertEqual(place.kind, .leading)
        }
        for active in 1 ..< 5 {
            let place = try XCTUnwrap(StripRest.flickTarget(from: active, direction: -1, in: strip))
            XCTAssertEqual(place.column, active - 1)
            XCTAssertEqual(place.viewStart, leading[active - 1], accuracy: 0.01)
        }
    }

    func testHowFastOrFarAFlickGoesDoesNotChangeWhereItLands() throws {
        let strip = standard
        for velocity in [700.0, 3000, 20000] {
            for travel in [CGFloat(50), 900, 4000] {
                let place = try XCTUnwrap(StripRest.releaseTarget(
                    .init(velocity: velocity, duration: 0.2), at: 859 + travel, active: 1, restingStart: 859, in: strip
                ))
                XCTAssertEqual(place.column, 2, "v=\(velocity) travel=\(travel)")
                XCTAssertEqual(place.viewStart, 1435.667, accuracy: 0.01)
            }
        }
    }

    func testAFlickPastEitherEndBouncesBackToWhereTheStripRested() throws {
        let strip = standard
        let atEnd = try XCTUnwrap(StripRest.releaseTarget(
            .init(velocity: 3000, duration: 0.1), at: 3950, active: 4, restingStart: 3886.5, in: strip
        ))
        XCTAssertEqual(atEnd.column, 4)
        XCTAssertEqual(atEnd.viewStart, 3886.5, accuracy: 0.01)
        XCTAssertEqual(atEnd.kind, .centred)
        let atStart = try XCTUnwrap(StripRest.releaseTarget(
            .init(velocity: -3000, duration: 0.1), at: -60, active: 0, restingStart: -6, in: strip
        ))
        XCTAssertEqual(atStart.column, 0)
        XCTAssertEqual(atStart.viewStart, -6, accuracy: 0.01)
        // Touched down while the strip was still moving: back to the active column's place nearest to there.
        let moving = try XCTUnwrap(StripRest.releaseTarget(
            .init(velocity: 3000, duration: 0.1), at: 3990, active: 4, restingStart: 3900, in: strip
        ))
        XCTAssertEqual(moving.viewStart, 3886.5, accuracy: 0.01)
        XCTAssertNil(StripRest.flickTarget(from: 4, direction: 1, in: strip))
        XCTAssertNil(StripRest.flickTarget(from: 0, direction: -1, in: strip))
    }

    func testASlowReleaseIsADragEvenWhenItEndsFast() throws {
        let place = try XCTUnwrap(StripRest.releaseTarget(
            .init(velocity: 5000, duration: 1.2), at: 300, active: 1, restingStart: 859, in: standard
        ))
        XCTAssertEqual(place.column, 1)
        XCTAssertEqual(place.kind, .centred)
    }

    // MARK: Holding a resting place

    func testAStripAtAnyPlaceOfTheActiveColumnStays() {
        let strip = standard
        for start in [CGFloat(1435.667), 1147.333, 859] {
            XCTAssertEqual(StripRest.settle(viewStart: start, active: 2, held: .free, in: strip), .stay)
        }
        // The last column flush left lies past the limits but is one of its places.
        XCTAssertEqual(StripRest.settle(viewStart: 4319, active: 4, held: .free, in: strip), .stay)
        // The first and last columns centred, desktop beside them.
        XCTAssertEqual(StripRest.settle(viewStart: -438.5, active: 0, held: .free, in: strip), .stay)
        XCTAssertEqual(StripRest.settle(viewStart: 3886.5, active: 4, held: .free, in: strip), .stay)
    }

    func testAFreeStripBeyondTheLimitsIsBroughtBack() {
        let strip = standard
        XCTAssertEqual(StripRest.settle(viewStart: -600, active: 0, held: .free, in: strip), .clamp(to: -438.5))
        XCTAssertEqual(StripRest.settle(viewStart: 1000, active: 2, held: .free, in: strip), .stay)
    }

    func testAHeldKindFollowsItsColumnsNewWidth() throws {
        // A centred at 1/3, then widened to 2/3: still centred.
        let widened = strip([1.0 / 2, 2.0 / 3, 2.0 / 3, 1, 1.0 / 2])
        let start = try XCTUnwrap(StripRest.viewStart(.centred, of: 1, in: widened))
        XCTAssertEqual(start, 865 - (1736 - 1147.333) / 2, accuracy: 0.01)
        XCTAssertEqual(StripRest.settle(viewStart: 282.333, active: 1, held: .centred, in: widened), .rest(at: start))
        XCTAssertEqual(StripRest.settle(viewStart: start, active: 1, held: .centred, in: widened), .stay)
        // Flush right follows the right edge; flush left stays put.
        let trailing = try XCTUnwrap(StripRest.viewStart(.trailing, of: 1, in: widened))
        XCTAssertEqual(trailing, 865 + 1147.333 + 6 - 1736, accuracy: 0.01)
        XCTAssertEqual(StripRest.viewStart(.leading, of: 1, in: widened) ?? .nan, 859, accuracy: 0.01)
        // Widened to full width, every kind is its one place.
        let full = strip([1.0 / 2, 1, 2.0 / 3])
        XCTAssertEqual(StripRest.viewStart(.trailing, of: 1, in: full) ?? .nan, 859, accuracy: 0.01)
    }

    // MARK: Rubber band

    func testInsideTheLimitsTheStripFollowsTheFingersExactly() {
        XCTAssertEqual(StripRest.rubberBanded(100, within: -438.5 ... 3886.5, viewSpan: viewSpan), 100)
    }

    func testBeyondTheLimitsTheStripResistsAndNeverPassesAQuarterScreen() {
        let limits: ClosedRange<CGFloat> = -438.5 ... 3886.5
        var previous = StripRest.rubberBanded(-438.5, within: limits, viewSpan: viewSpan)
        for excess in stride(from: CGFloat(50), through: 5000, by: 50) {
            let drawn = StripRest.rubberBanded(-438.5 - excess, within: limits, viewSpan: viewSpan)
            XCTAssertLessThan(drawn, previous)
            XCTAssertGreaterThan(drawn, -438.5 - excess)
            XCTAssertGreaterThan(drawn, -438.5 - viewSpan / 4)
            previous = drawn
        }
        let past = StripRest.rubberBanded(3886.5 + 200, within: limits, viewSpan: viewSpan)
        XCTAssertGreaterThan(past, 3886.5)
        XCTAssertLessThan(past, 3886.5 + 200)
    }

    func testTheRubberBandRoundTripsAndKeepsOverviewsCurve() {
        for value in [-2.0, -0.4, 0.3, 1.0, 1.7] {
            let drawn = RubberBand.band(value, within: 0 ... 1, dimension: 0.3)
            XCTAssertEqual(RubberBand.unband(drawn, within: 0 ... 1, dimension: 0.3), value, accuracy: 1e-9)
            XCTAssertEqual(OverviewNativeTransition.rubberBand(value), drawn, accuracy: 1e-12)
        }
        XCTAssertEqual(RubberBand.band(1.5, within: 0 ... 1, dimension: 0.3), 1 + 0.5 * 0.3 * 0.55 / (0.3 + 0.55 * 0.5))
    }
}
