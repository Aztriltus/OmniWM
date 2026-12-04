// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class ScreenArrangementMemoryTests: XCTestCase {
    private let laptop = ScreenIdentity(displayUUID: "22222222-2222-2222-2222-222222222222", name: "Built-in")!
    private let external = ScreenIdentity(displayUUID: "11111111-1111-1111-1111-111111111111", name: "4K")!

    // MARK: - Decision table

    func testFirstUseOfAScreenDerivesItsArrangement() {
        XCTAssertEqual(
            ScreenChange.decide(previous: laptop, current: external, known: []),
            .switchScreens(outgoing: laptop, incoming: external, arrival: .derive)
        )
    }

    func testAKnownScreenGetsItsArrangementBack() {
        XCTAssertEqual(
            ScreenChange.decide(previous: laptop, current: external, known: [external, laptop]),
            .switchScreens(outgoing: laptop, incoming: external, arrival: .restore)
        )
    }

    func testTheSameScreenInANewModeOnlyRevalidates() {
        XCTAssertEqual(ScreenChange.decide(previous: external, current: external, known: [external]), .revalidate)
        XCTAssertEqual(ScreenChange.decide(previous: external, current: external, known: []), .revalidate)
    }

    func testTheSameDisplayReadUnderAnotherIdentityOnlyRevalidates() {
        // macOS can report no UUID for a moment; the identity then falls back to the name. Same display: no switch.
        let byName = ScreenIdentity(displayUUID: nil, name: "Built-in")!
        XCTAssertEqual(
            ScreenChange.decide(previous: laptop, current: byName, known: [laptop, byName], sameDisplay: true),
            .revalidate
        )
        XCTAssertEqual(
            ScreenChange.decide(previous: laptop, current: byName, known: [laptop, byName]),
            .switchScreens(outgoing: laptop, incoming: byName, arrival: .restore),
            "two displays are still a switch"
        )
    }

    func testNoDisplayIsIgnored() {
        XCTAssertEqual(ScreenChange.decide(previous: external, current: nil, known: [external]), .ignore)
        XCTAssertEqual(ScreenChange.decide(previous: nil, current: nil, known: []), .ignore)
    }

    func testNoKnownPreviousScreenRevalidates() {
        XCTAssertEqual(ScreenChange.decide(previous: nil, current: external, known: [external]), .revalidate)
    }

    func testAFlapThroughNoDisplayComesBackToTheSameScreen() {
        // A -> none is ignored, so the next change still starts from A.
        XCTAssertEqual(ScreenChange.decide(previous: external, current: nil, known: []), .ignore)
        XCTAssertEqual(ScreenChange.decide(previous: external, current: external, known: []), .revalidate)
    }

    func testAFlapThroughAnotherScreenRestoresTheFirst() {
        XCTAssertEqual(
            ScreenChange.decide(previous: external, current: laptop, known: []),
            .switchScreens(outgoing: external, incoming: laptop, arrival: .derive)
        )
        XCTAssertEqual(
            ScreenChange.decide(previous: laptop, current: external, known: [external, laptop]),
            .switchScreens(outgoing: laptop, incoming: external, arrival: .restore)
        )
    }

    func testIdentityFollowsTheUUIDAndFallsBackToTheName() {
        XCTAssertEqual(
            ScreenIdentity(displayUUID: "11111111-1111-1111-1111-111111111111", name: "Renamed"),
            external
        )
        XCTAssertEqual(ScreenIdentity(displayUUID: nil, name: "Dell")?.key, "name:Dell")
        XCTAssertEqual(ScreenIdentity(displayUUID: "not a uuid", name: "Dell")?.key, "name:Dell")
        XCTAssertNil(ScreenIdentity(displayUUID: nil, name: ""))
    }

    // MARK: - Store

    func testTheStoreForgetsOnlyScreensWithNoOpenWindow() {
        var store = ScreenArrangementStore()
        store.save(arrangement([[1, 2], [3]]), for: laptop)
        store.save(arrangement([[4]]), for: external)

        store.forgetScreens(holdingNoneOf: [token(2), token(9)])

        XCTAssertEqual(store.screens, [laptop])
    }

    func testSavingAnEmptyStripForgetsTheScreen() {
        var store = ScreenArrangementStore()
        store.save(arrangement([[1]]), for: laptop)
        store.save(arrangement([]), for: laptop)
        XCTAssertTrue(store.screens.isEmpty)
    }

    func testAnArrangementHoldingOnlyTheEmptyTileIsNotAKnownScreen() {
        var store = ScreenArrangementStore()
        store.save(arrangement([[]], widths: [0.5], desktopTile: 0), for: laptop)
        store.save(arrangement([[1]]), for: external)

        XCTAssertEqual(store.screens, [external])
        XCTAssertNotNil(store.arrangement(for: laptop), "the tile's width is still remembered")
        store.forgetScreens(holdingNoneOf: [])
        XCTAssertNotNil(store.arrangement(for: laptop))
    }

    func testDerivingTakesTheSavedTilesWidthWhenTheScreenOffersIt() {
        let current = arrangement([[1], [], [2]], widths: [0.5, 1.0 / 3.0, 0.5], desktopTile: 1)
        let savedTile = arrangement([[]], widths: [0.5], desktopTile: 0).columns[0]

        let derived = ScreenArrangement.derived(from: current, for: oneRow(), savedTile: savedTile)

        XCTAssertEqual(derived.columns.map(\.windows), tokens([[1], [], [2]]))
        XCTAssertTrue(derived.columns[1].isDesktopTile, "the tile keeps its place in the order")
        XCTAssertEqual(derived.columns[1].sizing.sizing.width, .proportion(0.5))
        XCTAssertEqual(derived.columns[0].sizing.sizing.width, .proportion(1.0 / 3.0))
    }

    // MARK: - Transformations

    func testDerivingForOneRowSplitsStacksAndKeepsTabs() {
        let current = arrangement(
            [[1, 2, 3], [4], [5, 6]],
            widths: [1.0 / 3.0, 0.5, 2.0 / 3.0],
            tabbed: [2],
            heights: [1: .auto(weight: 2)]
        )

        let derived = ScreenArrangement.derived(from: current, for: ScreenProfile(kind: .laptop))

        // Index 0 is the bottom of a column, so a stack's top window (the last one) becomes the leftmost column.
        XCTAssertEqual(derived.columns.map(\.windows), tokens([[3], [2], [1], [4], [5, 6]]))
        XCTAssertEqual(derived.columns.map(\.sizing.sizing.width), Array(repeating: .proportion(1), count: 5))
        XCTAssertEqual(derived.columns.map(\.displayMode), [.normal, .normal, .normal, .normal, .tabbed])
        XCTAssertEqual(derived.columns[0].id, current.columns[0].id)
        XCTAssertEqual(Set(derived.columns.map(\.id)).count, 5)
        XCTAssertEqual(derived.columns[2].sizing.windows[token(1)]?.height, .default)
    }

    func testDerivingForTwoRowsKeepsStacks() {
        let current = arrangement([[1, 2], [3]], widths: [1, 1])

        let derived = ScreenArrangement.derived(from: current, for: ScreenProfile(kind: .large))

        XCTAssertEqual(derived.columns.map(\.windows), tokens([[1, 2], [3]]))
        XCTAssertEqual(derived.columns.map(\.sizing.sizing.width), [.proportion(1.0 / 3.0), .proportion(1.0 / 3.0)])
    }

    func testDroppingClosedWindowsRemovesEmptyColumnsAndFollowsTheActiveTab() {
        let saved = arrangement([[1, 2], [3], [4, 5, 6]], tabbed: [2], active: [2: 2])

        let kept = ScreenArrangement.droppingClosedWindows(saved, keeping: [token(1), token(4), token(6)])

        XCTAssertEqual(kept.columns.map(\.windows), tokens([[1], [4, 6]]))
        XCTAssertEqual(kept.columns[1].activeTile, 1)
    }

    func testNewWindowsGoAfterTheWindowBeforeThemAtTheOpeningWidth() {
        let saved = arrangement([[1, 2], [3]], widths: [0.5, 0.5])
        let current = arrangement([[3], [1], [7], [2], [8], [9]])

        let merged = ScreenArrangement.mergingNewWindows(
            into: saved,
            from: current,
            profile: ScreenProfile(kind: .large)
        )

        XCTAssertEqual(merged.columns.map(\.windows), tokens([[1, 2], [8], [9], [7], [3]]))
        XCTAssertEqual(merged.columns[3].sizing.sizing.width, .proportion(1.0 / 3.0))
    }

    func testANewFirstWindowGoesBeforeTheWindowAfterIt() {
        let saved = arrangement([[1], [2]])
        let current = arrangement([[5], [2], [1]])

        let merged = ScreenArrangement.mergingNewWindows(into: saved, from: current, profile: ScreenProfile(kind: .laptop))

        XCTAssertEqual(merged.columns.map(\.windows), tokens([[1], [5], [2]]))
    }

    func testRestoringDropsMergesAndRevalidatesInOnePass() {
        let saved = arrangement([[1, 2], [3]], widths: [1.0 / 3.0, 2.0 / 3.0])
        let current = arrangement([[1], [3], [4]], focused: 4)
        let quarters = ScreenProfile(kind: .large, divisions: .normalized([4]))

        let restored = ScreenArrangement.restored(saved, current: current, profile: quarters)

        XCTAssertEqual(restored.columns.map(\.windows), tokens([[1], [3], [4]]))
        XCTAssertEqual(
            restored.columns.map(\.sizing.sizing.width),
            [.proportion(0.25), .proportion(0.75), .proportion(0.25)]
        )
        XCTAssertEqual(restored.focused, token(4))
    }

    func testRevalidatingMovesOnlyWidthsThatAreNotTheScreensWidths() {
        let quarters = ScreenProfile(kind: .external, divisions: .normalized([2, 4]))
        let saved = arrangement([[1], [2], [3], [4]], widths: [1.0 / 3.0, 0.5, 2.0 / 3.0, 0.75])

        XCTAssertTrue(ScreenArrangement.needsWidthRevalidation(saved, for: quarters))
        let revalidated = ScreenArrangement.revalidatingWidths(saved, for: quarters)

        XCTAssertEqual(
            revalidated.columns.map(\.sizing.sizing.width),
            [.proportion(0.25), .proportion(0.5), .proportion(0.75), .proportion(0.75)]
        )
        XCTAssertEqual(revalidated.columns.map(\.sizing.sizing.presetWidthIndex), [0, 1, 2, 2])
        XCTAssertFalse(ScreenArrangement.needsWidthRevalidation(revalidated, for: quarters))
    }

    // MARK: - Re-tile all

    private func twoRows(opening: ScreenFraction = ScreenFraction(1, 2)) -> ScreenProfile {
        ScreenProfile(kind: .external, divisions: .normalized([2]), openingWidth: opening, rows: 2)
    }

    private func oneRow() -> ScreenProfile {
        ScreenProfile(kind: .large, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 3), rows: 1)
    }

    func testRetilingToOneRowGivesEveryWindowItsOwnColumnInReadingOrder() {
        // Index 0 is the bottom of a column: [1, 2] reads 2 then 1.
        let current = arrangement([[1, 2], [3], [4, 5, 6]], widths: [1, 0.5, 2.0 / 3.0], tabbed: [2])

        let retiled = ScreenArrangement.retiled(current, for: oneRow())

        XCTAssertEqual(retiled.columns.map(\.windows), tokens([[2], [1], [3], [6], [5], [4]]))
        XCTAssertEqual(retiled.columns.map(\.sizing.sizing.width), Array(repeating: .proportion(1.0 / 3.0), count: 6))
        XCTAssertTrue(retiled.columns.allSatisfy { $0.displayMode == .normal })
        XCTAssertEqual(Set(retiled.columns.map(\.id)).count, 6)
    }

    func testRetilingToTwoRowsPairsWindowsFirstOnTop() {
        let current = arrangement([[1], [2], [3], [4]])

        let retiled = ScreenArrangement.retiled(current, for: twoRows())

        // 1 on top of 2: the top window is the last in a column.
        XCTAssertEqual(retiled.columns.map(\.windows), tokens([[2, 1], [4, 3]]))
    }

    func testRetilingNeverPairsWindowsWhoseMinimumHeightsCannotShareAColumn() {
        let current = arrangement([[1], [2], [3], [4]])
        let fit = RetileFit(minimums: [token(1): 100, token(2): 900, token(3): 100, token(4): 100], space: 1000, gap: 10)

        let retiled = ScreenArrangement.retiled(current, for: twoRows(), fit: fit)

        // 1 + 2 need 1000 plus 30 of gaps; 2 + 3 likewise; 3 + 4 fit.
        XCTAssertEqual(retiled.columns.map(\.windows), tokens([[1], [2], [4, 3]]))
    }

    func testRetilingAnOddCountToTwoRowsLeavesTheLastWindowAlone() {
        let current = arrangement([[1], [2], [3], [4], [5]])

        let retiled = ScreenArrangement.retiled(current, for: twoRows())

        XCTAssertEqual(retiled.columns.map(\.windows), tokens([[2, 1], [4, 3], [5]]))
    }

    func testRetilingFlattensStacksAndTabsInReadingOrderBeforePairing() {
        // Reading order: 3, 2, 1 (stack, top first), 4, 6, 5 (tabs, top first).
        let current = arrangement([[1, 2, 3], [4], [5, 6]], tabbed: [2], active: [2: 1])

        let retiled = ScreenArrangement.retiled(current, for: twoRows())

        XCTAssertEqual(retiled.columns.map(\.windows), tokens([[2, 3], [4, 1], [5, 6]]))
        XCTAssertTrue(retiled.columns.allSatisfy { $0.displayMode == .normal })
    }

    func testRetilingClearsFullWidthFullscreenAndHeightsAndUsesTheOpeningWidth() {
        let current = arrangement(
            [[1], [2, 3]],
            widths: [1, 0.5],
            heights: [2: .auto(weight: 3), 3: .fixed(200)],
            fullWidth: [0],
            fullscreen: [1]
        )
        let profile = twoRows(opening: ScreenFraction(1, 2))

        let retiled = ScreenArrangement.retiled(current, for: profile)

        XCTAssertEqual(retiled.columns.map(\.windows), tokens([[3, 1], [2]]))
        for column in retiled.columns {
            XCTAssertEqual(column.sizing.sizing.width, .proportion(0.5))
            XCTAssertEqual(column.sizing.sizing.presetWidthIndex, profile.widths.firstIndex(of: ScreenFraction(1, 2)))
            XCTAssertFalse(column.sizing.sizing.isFullWidth)
            XCTAssertNil(column.sizing.sizing.savedWidth)
            for spans in column.sizing.windows.values {
                XCTAssertEqual(spans.height, .default)
                XCTAssertEqual(spans.sizingMode, .normal)
            }
            XCTAssertEqual(Set(column.sizing.windows.keys), Set(column.windows))
        }
    }

    func testRetilingKeepsTheDesktopTileInPlaceAndDoesNotPairAcrossIt() {
        let current = arrangement([[1], [2], [8, 9], [3], [4]], widths: [0.5, 0.5, 1, 0.5, 0.5], desktopTile: 2)

        let retiled = ScreenArrangement.retiled(current, for: twoRows())

        XCTAssertEqual(retiled.columns.map(\.windows), tokens([[2, 1], [8, 9], [4, 3]]))
        XCTAssertTrue(retiled.columns[1].isDesktopTile)
        XCTAssertEqual(retiled.columns[1].id, current.columns[2].id)
        XCTAssertEqual(retiled.columns[1].sizing, current.columns[2].sizing, "the tile is not touched")
    }

    func testRetilingKeepsFocusAndColumnIdsOfColumnsThatStay() {
        let current = arrangement([[1], [2], [3]], focused: 2)

        let retiled = ScreenArrangement.retiled(current, for: twoRows())

        XCTAssertEqual(retiled.focused, token(2))
        XCTAssertEqual(retiled.columns.map(\.id), [current.columns[0].id, current.columns[2].id])
        XCTAssertEqual(retiled.columns[0].windows[retiled.columns[0].activeTile], token(2))
    }

    // MARK: - Helpers

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 3, windowId: id)
    }

    private func tokens(_ columns: [[Int]]) -> [[WindowToken]] {
        columns.map { $0.map(token) }
    }

    private func arrangement(
        _ columns: [[Int]],
        widths: [Double]? = nil,
        tabbed: Set<Int> = [],
        active: [Int: Int] = [:],
        heights: [Int: WeightedSize] = [:],
        focused: Int? = nil,
        desktopTile: Int? = nil,
        fullWidth: Set<Int> = [],
        fullscreen: Set<Int> = []
    ) -> NiriLayoutSnapshot {
        NiriLayoutSnapshot(
            columns: columns.enumerated().map { index, ids in
                NiriLayoutSnapshot.Column(
                    id: NodeId(),
                    windows: ids.map(token),
                    sizing: NiriColumnSizing(
                        sizing: NiriContainerSizingState(
                            width: .proportion(CGFloat(widths?[index] ?? 0.5)),
                            presetWidthIndex: nil,
                            isFullWidth: fullWidth.contains(index),
                            savedWidth: fullWidth.contains(index) ? .proportion(0.5) : nil,
                            hasManualSingleWindowWidthOverride: false
                        ),
                        fittedWidth: nil,
                        fittedHeight: nil,
                        windows: Dictionary(uniqueKeysWithValues: ids.map { id in
                            (
                                token(id),
                                NiriWindowSpans(
                                    height: heights[id] ?? .default,
                                    windowWidth: .default,
                                    savedHeight: nil,
                                    sizingMode: fullscreen.contains(id) ? .fullscreen : .normal
                                )
                            )
                        })
                    ),
                    displayMode: tabbed.contains(index) ? .tabbed : .normal,
                    activeTile: active[index] ?? 0,
                    isDesktopTile: desktopTile == index
                )
            },
            manualWidthColumnCount: nil,
            manualHeightColumnCount: nil,
            focused: focused.map(token)
        )
    }
}
