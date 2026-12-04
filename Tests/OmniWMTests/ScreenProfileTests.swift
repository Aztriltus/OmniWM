// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

final class ScreenProfileTests: XCTestCase {
    private func f(_ numerator: Int, _ denominator: Int) -> ScreenFraction {
        ScreenFraction(numerator, denominator)
    }

    private func profile(_ divisions: [Int], opening: ScreenFraction? = nil) -> ScreenProfile {
        ScreenProfile(kind: .external, divisions: ScreenDivisions.normalized(divisions), openingWidth: opening)
    }

    // MARK: Classification

    func testBuiltInDisplayIsLaptopAtAnyWidth() {
        XCTAssertEqual(ScreenKind.classify(isBuiltIn: true, widthInPoints: 1512), .laptop)
        XCTAssertEqual(ScreenKind.classify(isBuiltIn: true, widthInPoints: 5000), .laptop)
    }

    func testExternalDisplayIsLargeFromThreeThousandPoints() {
        XCTAssertEqual(ScreenKind.classify(isBuiltIn: false, widthInPoints: 2999.5), .external)
        XCTAssertEqual(ScreenKind.classify(isBuiltIn: false, widthInPoints: 3000), .large)
        XCTAssertEqual(ScreenKind.classify(isBuiltIn: false, widthInPoints: 3840), .large)
        XCTAssertEqual(ScreenKind.classify(isBuiltIn: false, widthInPoints: 1920), .external)
    }

    func testOnlyLargeHasTwoRowsByDefault() {
        XCTAssertEqual(ScreenProfile.defaults(for: .laptop).rows, 1)
        XCTAssertEqual(ScreenProfile.defaults(for: .external).rows, 1)
        XCTAssertEqual(ScreenProfile.defaults(for: .large).rows, 2)
    }

    func testRowsAreStoredAndAnythingButOneOrTwoFallsBackToTheDefault() {
        XCTAssertEqual(ScreenProfile(kind: .laptop, rows: 2).rows, 2)
        XCTAssertEqual(ScreenProfile(kind: .large, rows: 1).rows, 1)
        for invalid in [0, 3, -1] {
            XCTAssertEqual(ScreenProfile(kind: .laptop, rows: invalid).rows, 1, "\(invalid)")
            XCTAssertEqual(ScreenProfile(kind: .large, rows: invalid).rows, 2, "\(invalid)")
        }
    }

    func testChangingDivisionsOrOpeningWidthKeepsRows() {
        let profile = ScreenProfile(kind: .laptop, rows: 2)
        XCTAssertEqual(profile.toggling(4).rows, 2)
        XCTAssertEqual(profile.opening(at: ScreenFraction(1, 2)).rows, 2)
        XCTAssertEqual(profile.withRows(1).rows, 1)
        XCTAssertEqual(profile.withRows(1).divisions, profile.divisions)
    }

    // MARK: Fractions

    func testFractionsReduceAndCompareExactly() {
        XCTAssertEqual(f(2, 4), f(1, 2))
        XCTAssertEqual(f(4, 4), .whole)
        XCTAssertEqual(f(2, 3).description, "2/3")
        XCTAssertEqual(ScreenFraction.whole.description, "1")
        XCTAssertLessThan(f(1, 3), f(1, 2))
        XCTAssertEqual(f(1, 3).value, 1.0 / 3.0)
    }

    func testFractionParsing() {
        XCTAssertEqual(ScreenFraction(parsing: "1/3"), f(1, 3))
        XCTAssertEqual(ScreenFraction(parsing: " 3 / 4 "), f(3, 4))
        XCTAssertEqual(ScreenFraction(parsing: "1"), .whole)
        XCTAssertEqual(ScreenFraction(parsing: "2/2"), .whole)
        XCTAssertNil(ScreenFraction(parsing: "4/3"))
        XCTAssertNil(ScreenFraction(parsing: "0/3"))
        XCTAssertNil(ScreenFraction(parsing: "1/0"))
        XCTAssertNil(ScreenFraction(parsing: "0.5"))
        XCTAssertNil(ScreenFraction(parsing: "2"))
    }

    // MARK: Widths per division set

    func testWidthsForEachDivisionSubset() {
        XCTAssertEqual(profile([2]).widths, [f(1, 2), .whole])
        XCTAssertEqual(profile([3]).widths, [f(1, 3), f(2, 3), .whole])
        XCTAssertEqual(profile([4]).widths, [f(1, 4), f(1, 2), f(3, 4), .whole])
        XCTAssertEqual(profile([2, 3]).widths, [f(1, 3), f(1, 2), f(2, 3), .whole])
        XCTAssertEqual(profile([2, 4]).widths, [f(1, 4), f(1, 2), f(3, 4), .whole])
        XCTAssertEqual(profile([3, 4]).widths, [f(1, 4), f(1, 3), f(1, 2), f(2, 3), f(3, 4), .whole])
        XCTAssertEqual(profile([2, 3, 4]).widths, [f(1, 4), f(1, 3), f(1, 2), f(2, 3), f(3, 4), .whole])
    }

    func testDivisionsAreNormalised() {
        XCTAssertEqual(ScreenDivisions.normalized([3, 2, 3]).values, [2, 3])
        XCTAssertEqual(ScreenDivisions.normalized([4, 5, 1]).values, [4])
        XCTAssertEqual(ScreenDivisions.normalized([]).values, [2, 3])
        XCTAssertEqual(ScreenDivisions.normalized([5, 6]).values, [2, 3])
        XCTAssertNil(ScreenDivisions([]))
    }

    // MARK: Defaults and opening width

    func testDefaultsPerKind() {
        for kind in ScreenKind.allCases {
            XCTAssertEqual(ScreenProfile.defaults(for: kind).divisions.values, [2, 3])
        }
        XCTAssertEqual(ScreenProfile.defaults(for: .laptop).openingWidth, .whole)
        XCTAssertEqual(ScreenProfile.defaults(for: .external).openingWidth, f(1, 2))
        XCTAssertEqual(ScreenProfile.defaults(for: .large).openingWidth, f(1, 3))
    }

    func testOpeningWidthOutsideWidthsFallsBackToNearest() {
        XCTAssertEqual(profile([4], opening: f(1, 3)).openingWidth, f(1, 4))
        XCTAssertEqual(profile([4], opening: f(2, 3)).openingWidth, f(3, 4))
        XCTAssertEqual(profile([3], opening: f(1, 2)).openingWidth, f(2, 3), "1/2 sits between 1/3 and 2/3; the wider wins")
        XCTAssertEqual(profile([2, 3], opening: f(2, 3)).openingWidth, f(2, 3))
        XCTAssertEqual(
            ScreenProfile(kind: .large, divisions: ScreenDivisions.normalized([2])).openingWidth,
            f(1, 2),
            "Large's default 1/3 is not a halves width"
        )
    }

    // MARK: Nearest, next, previous

    func testNearestWidth() {
        let profile = profile([2, 3])
        XCTAssertEqual(profile.nearestWidth(to: 0.1), f(1, 3))
        XCTAssertEqual(profile.nearestWidth(to: 0.4), f(1, 3))
        XCTAssertEqual(profile.nearestWidth(to: 0.43), f(1, 2))
        XCTAssertEqual(profile.nearestWidth(to: 0.8), f(2, 3))
        XCTAssertEqual(profile.nearestWidth(to: 0.84), .whole)
        XCTAssertEqual(profile.nearestWidth(to: 0.9), .whole)
        XCTAssertEqual(profile.nearestWidth(to: 1.4), .whole)
    }

    func testNearestWidthTieGoesToTheWider() {
        let halves = profile([2])
        XCTAssertEqual(halves.nearestWidth(to: 0.75), .whole)
        let quarters = profile([4])
        XCTAssertEqual(quarters.nearestWidth(to: 0.375), f(1, 2))
        XCTAssertEqual(quarters.nearestWidth(to: 0.625), f(3, 4))
    }

    func testNextWiderAndNarrower() {
        let profile = profile([2, 3])
        XCTAssertEqual(profile.nextWider(than: 1.0 / 3.0), f(1, 2))
        XCTAssertEqual(profile.nextWider(than: 0.5), f(2, 3))
        XCTAssertEqual(profile.nextWider(than: 0.4), f(1, 2))
        XCTAssertEqual(profile.nextWider(than: 0.2), f(1, 3))
        XCTAssertNil(profile.nextWider(than: 1))
        XCTAssertEqual(profile.nextNarrower(than: 1), f(2, 3))
        XCTAssertEqual(profile.nextNarrower(than: 0.5), f(1, 3))
        XCTAssertEqual(profile.nextNarrower(than: 0.6), f(1, 2))
        XCTAssertNil(profile.nextNarrower(than: 1.0 / 3.0))
        XCTAssertNil(profile.nextNarrower(than: 0.1))
    }

    func testNextTreatsAShareWithinToleranceAsOnTheWidth() {
        let profile = profile([2, 3])
        XCTAssertEqual(profile.nextWider(than: 0.5004), f(2, 3))
        XCTAssertEqual(profile.nextNarrower(than: 0.4996), f(1, 3))
        XCTAssertEqual(profile.index(of: 0.3334), 0)
        XCTAssertNil(profile.index(of: 0.4))
    }

    // MARK: Settling a drag

    func testSettledWidthIsNearestWhenWindowsAllowIt() {
        let profile = profile([2, 3])
        XCTAssertEqual(profile.settledWidth(forShare: 0.45, minimumShare: 0.1), f(1, 2))
        XCTAssertEqual(profile.settledWidth(forShare: 0.36, minimumShare: 0.1), f(1, 3))
    }

    func testSettledWidthMovesUpPastTheWindowsMinimum() {
        let profile = profile([2, 3])
        XCTAssertEqual(profile.settledWidth(forShare: 0.36, minimumShare: 0.4), f(1, 2))
        XCTAssertEqual(profile.settledWidth(forShare: 0.36, minimumShare: 0.6), f(2, 3))
        XCTAssertEqual(profile.settledWidth(forShare: 0.36, minimumShare: 0.95), .whole)
        XCTAssertEqual(profile.settledWidth(forShare: 0.36, minimumShare: 1.2), .whole)
    }

    func testSettledWidthStaysWithinTheWindowsMaximum() {
        let profile = profile([2, 3])
        XCTAssertEqual(profile.settledWidth(forShare: 0.5834, minimumShare: 0.1), f(2, 3), "a tie goes to the wider")
        XCTAssertEqual(profile.settledWidth(forShare: 0.5834, minimumShare: 0.1, maximumShare: 0.5834), f(1, 2))
        XCTAssertEqual(profile.settledWidth(forShare: 0.9, minimumShare: 0.1, maximumShare: 0.4), f(1, 3))
        XCTAssertEqual(
            profile.settledWidth(forShare: 0.9, minimumShare: 0.6, maximumShare: 0.4),
            f(2, 3),
            "when no width fits both, the minimum wins"
        )
    }

    func testVisibleColumnCountFollowsOpeningWidth() {
        XCTAssertEqual(ScreenProfile.defaults(for: .laptop).visibleColumnCount, 1)
        XCTAssertEqual(ScreenProfile.defaults(for: .external).visibleColumnCount, 2)
        XCTAssertEqual(ScreenProfile.defaults(for: .large).visibleColumnCount, 3)
        XCTAssertEqual(profile([2, 3], opening: f(2, 3)).visibleColumnCount, 2)
    }
}
