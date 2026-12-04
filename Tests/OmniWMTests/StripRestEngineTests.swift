// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

/// Where the engine rests the strip: releases, focus changes and idle relayouts, on a 1736 pt screen with a 6 pt gap.
/// The strip is the empty desktop tile at 1/2, then windows at 1/3 (A), 2/3 (B), full width (C) and 1/2 (D).
@MainActor
final class StripRestEngineTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 1736, height: 1000)
    private let gap: CGFloat = 6
    private let tile = 0, columnA = 1, columnB = 2, columnC = 3, columnD = 4

    private struct Fixture {
        let engine: NiriLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        var tokens: [WindowToken]
        var state = ViewportState()

        var columns: [NiriContainer] {
            engine.columns(in: workspaceId)
        }

        func window(in column: Int) -> NiriWindow? {
            columns[column].windowNodes.first
        }
    }

    private func makeFixture(shares: [CGFloat] = [1.0 / 3, 2.0 / 3, 1, 1.0 / 2]) -> Fixture {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let monitor = Monitor(
            id: Monitor.ID(displayId: 41), displayId: 41, frame: frame, visibleFrame: frame,
            hasNotch: false, backingScale: 2, name: "Strip rest"
        )
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: monitor)],
            orientations: [monitor.id: .horizontal]
        )
        var tokens: [WindowToken] = []
        var previous: NiriWindow?
        for index in shares.indices {
            let token = WindowToken(pid: 4_100, windowId: index + 1)
            previous = engine.addWindow(token: token, to: workspaceId, afterSelection: previous?.id)
            tokens.append(token)
        }
        let desktopTile = engine.ensureDesktopTile(in: workspaceId)
        desktopTile.width = .proportion(0.5)
        desktopTile.isFullWidth = false
        for (column, share) in zip(engine.columns(in: workspaceId).dropFirst(), shares) {
            column.width = .proportion(share)
            column.isFullWidth = false
        }
        for column in engine.columns(in: workspaceId) {
            column.cachedWidth = 0
        }
        engine.resolvePrimaryContainerSpans(
            in: workspaceId, workingFrame: frame, gaps: gap, orientation: .horizontal
        )
        return Fixture(engine: engine, workspaceId: workspaceId, tokens: tokens)
    }

    private func context(_ fixture: Fixture, motion: MotionSnapshot = .disabled) -> NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: fixture.workspaceId, motion: motion, workingFrame: frame, gaps: gap, orientation: .horizontal
        )
    }

    // MARK: Places, worked out independently of the policy

    private func spans(_ fixture: Fixture) -> [CGFloat] {
        fixture.columns.map(\.settledWidth)
    }

    private func position(_ index: Int, _ fixture: Fixture) -> CGFloat {
        spans(fixture).prefix(index).reduce(0) { $0 + $1 + gap }
    }

    private func leading(_ index: Int, _ fixture: Fixture) -> CGFloat {
        spans(fixture)[index] >= frame.width - 2 * gap - 0.5 ? centred(index, fixture) : position(index, fixture) - gap
    }

    private func centred(_ index: Int, _ fixture: Fixture) -> CGFloat {
        position(index, fixture) - (frame.width - spans(fixture)[index]) / 2
    }

    private func trailing(_ index: Int, _ fixture: Fixture) -> CGFloat {
        position(index, fixture) + spans(fixture)[index] + gap - frame.width
    }

    private func viewStart(_ fixture: Fixture) -> CGFloat {
        position(fixture.state.activeColumnIndex, fixture) + fixture.state.viewOffset
    }

    /// Puts the strip at rest with `index` active and the screen's left edge at `start`.
    private func rest(_ fixture: inout Fixture, on index: Int, at start: CGFloat, kind: StripRest.Kind) {
        fixture.state.activeColumnIndex = index
        fixture.state.selectedNodeId = fixture.window(in: index)?.id
        fixture.state.jumpOffset(to: start - position(index, fixture))
        fixture.state.noteRest(kind)
    }

    private func release(
        _ fixture: inout Fixture,
        at start: CGFloat,
        velocity: Double,
        duration: TimeInterval,
        motion: MotionSnapshot = .disabled
    ) {
        let offset = start - position(fixture.state.activeColumnIndex, fixture)
        fixture.engine.endProjectedGesture(
            state: &fixture.state,
            context: context(fixture, motion: motion),
            currentOffset: Double(offset),
            release: .init(velocity: velocity, duration: duration),
            viewFrame: frame,
            scale: 2
        )
    }

    /// What a relayout does while nothing moves: show the selection, then settle the viewport.
    @discardableResult
    private func idlePasses(_ fixture: inout Fixture) -> Bool {
        let before = fixture.state.viewOffset
        if let id = fixture.state.selectedNodeId, let node = fixture.engine.findNode(by: id, in: fixture.workspaceId) {
            fixture.engine.ensureSelectionVisible(node: node, context: context(fixture), state: &fixture.state)
        }
        let corrected = fixture.engine.correctViewportAfterColumnRemoval(
            context: context(fixture), state: &fixture.state
        )
        return corrected || abs(fixture.state.viewOffset - before) > 0.5
    }

    func testTheFixtureHasTheWidthsItSays() {
        let fixture = makeFixture()
        let expected: [CGFloat] = [859, 570.667, 1147.333, 1724, 859]
        for (span, wanted) in zip(spans(fixture), expected) {
            XCTAssertEqual(span, wanted, accuracy: 0.5)
        }
        XCTAssertTrue(fixture.columns[tile].isDesktopTile)
    }

    // MARK: Flicks

    func testAFlickFromEachColumnMovesExactlyOneColumnAndLandsFlushLeftWhateverItsSpeed() {
        for velocity in [700.0, 3000, 20000] {
            for start in tile ..< columnD {
                var fixture = makeFixture()
                rest(&fixture, on: start, at: leading(start, fixture), kind: .leading)
                release(&fixture, at: leading(start, fixture) + CGFloat(velocity) * 0.15, velocity: velocity, duration: 0.2)
                XCTAssertEqual(fixture.state.activeColumnIndex, start + 1, "v=\(velocity) from \(start)")
                XCTAssertEqual(viewStart(fixture), leading(start + 1, fixture), accuracy: 0.5, "v=\(velocity)")
                XCTAssertEqual(fixture.state.heldRest, .leading)
                XCTAssertEqual(fixture.state.selectedNodeId, fixture.window(in: start + 1)?.id)
            }
            for start in columnA ... columnD {
                var fixture = makeFixture()
                rest(&fixture, on: start, at: centred(start, fixture), kind: .centred)
                release(&fixture, at: centred(start, fixture) - CGFloat(velocity) * 0.15, velocity: -velocity, duration: 0.1)
                XCTAssertEqual(fixture.state.activeColumnIndex, start - 1, "v=-\(velocity) from \(start)")
                XCTAssertEqual(viewStart(fixture), leading(start - 1, fixture), accuracy: 0.5)
            }
        }
    }

    func testAFlickOutwardAtEitherEndBouncesBackToWhereItRested() {
        var last = makeFixture()
        rest(&last, on: columnD, at: centred(columnD, last), kind: .centred)
        release(&last, at: centred(columnD, last) + 120, velocity: 3000, duration: 0.1)
        XCTAssertEqual(last.state.activeColumnIndex, columnD)
        XCTAssertEqual(viewStart(last), centred(columnD, last), accuracy: 0.5)
        XCTAssertEqual(last.state.heldRest, .centred)

        var first = makeFixture()
        rest(&first, on: tile, at: leading(tile, first), kind: .leading)
        release(&first, at: leading(tile, first) - 120, velocity: -3000, duration: 0.1)
        XCTAssertEqual(first.state.activeColumnIndex, tile)
        XCTAssertEqual(viewStart(first), leading(tile, first), accuracy: 0.5)
    }

    func testAFlickOntoTheLastColumnLandsItFlushLeftAndTheIdlePassesKeepItThere() {
        var fixture = makeFixture()
        rest(&fixture, on: columnC, at: leading(columnC, fixture), kind: .leading)
        release(&fixture, at: leading(columnC, fixture) + 300, velocity: 2500, duration: 0.15)
        XCTAssertEqual(fixture.state.activeColumnIndex, columnD)
        XCTAssertEqual(viewStart(fixture), leading(columnD, fixture), accuracy: 0.5)

        for _ in 0 ..< 3 {
            XCTAssertFalse(idlePasses(&fixture))
        }
        XCTAssertEqual(viewStart(fixture), leading(columnD, fixture), accuracy: 0.5)
    }

    // MARK: Drags

    func testASlowDragSettlesOnTheNearestPlaceOfTheNearestColumn() {
        let fixture = makeFixture()
        let cases: [(start: CGFloat, column: Int, place: CGFloat, kind: StripRest.Kind)] = [
            (0, tile, leading(tile, fixture), .leading),
            (-400, tile, centred(tile, fixture), .centred),
            (-280, columnA, trailing(columnA, fixture), .trailing),
            (300, columnA, centred(columnA, fixture), .centred),
            (1100, columnB, centred(columnB, fixture), .centred),
            (1400, columnB, leading(columnB, fixture), .leading),
            (2400, columnC, leading(columnC, fixture), .leading),
            (3500, columnD, trailing(columnD, fixture), .trailing),
            (3800, columnD, centred(columnD, fixture), .centred)
        ]
        for testCase in cases {
            var fixture = makeFixture()
            rest(&fixture, on: columnA, at: leading(columnA, fixture), kind: .leading)
            release(&fixture, at: testCase.start, velocity: 80, duration: 0.9)
            XCTAssertEqual(fixture.state.activeColumnIndex, testCase.column, "released at \(testCase.start)")
            XCTAssertEqual(viewStart(fixture), testCase.place, accuracy: 0.5, "released at \(testCase.start)")
            XCTAssertEqual(fixture.state.heldRest, testCase.kind, "released at \(testCase.start)")
        }
    }

    func testALongDragAcrossFourColumnsLandsWhereItIsReleased() {
        var fixture = makeFixture()
        rest(&fixture, on: tile, at: leading(tile, fixture), kind: .leading)
        release(&fixture, at: 3470, velocity: 400, duration: 2.4)
        XCTAssertEqual(fixture.state.activeColumnIndex, columnD)
        XCTAssertEqual(viewStart(fixture), trailing(columnD, fixture), accuracy: 0.5)
    }

    func testADragBeyondEitherLimitReturnsToTheEndColumnCentred() {
        var before = makeFixture()
        rest(&before, on: columnA, at: leading(columnA, before), kind: .leading)
        release(&before, at: -900, velocity: -50, duration: 1.5)
        XCTAssertEqual(before.state.activeColumnIndex, tile)
        XCTAssertEqual(viewStart(before), centred(tile, before), accuracy: 0.5)

        var after = makeFixture()
        rest(&after, on: columnC, at: leading(columnC, after), kind: .leading)
        release(&after, at: 5200, velocity: 50, duration: 1.5)
        XCTAssertEqual(after.state.activeColumnIndex, columnD)
        XCTAssertEqual(viewStart(after), centred(columnD, after), accuracy: 0.5)
    }

    func testTheRubberBandStartsAtTheLimitsAndTakesInWhereTheStripIs() throws {
        var fixture = makeFixture()
        rest(&fixture, on: tile, at: leading(tile, fixture), kind: .leading)
        let band = try XCTUnwrap(fixture.engine.gestureRestingRange(
            state: fixture.state, context: context(fixture), viewFrame: frame, scale: 2
        ))
        XCTAssertEqual(band.range.lowerBound, Double(centred(tile, fixture) - leading(tile, fixture)), accuracy: 0.5)
        XCTAssertEqual(band.range.upperBound, Double(centred(columnD, fixture) - leading(tile, fixture)), accuracy: 0.5)
        XCTAssertEqual(band.dimension, 434, accuracy: 0.001)

        rest(&fixture, on: columnD, at: leading(columnD, fixture), kind: .leading)
        let beyond = try XCTUnwrap(fixture.engine.gestureRestingRange(
            state: fixture.state, context: context(fixture), viewFrame: frame, scale: 2
        ))
        XCTAssertEqual(beyond.range.upperBound, 0)
    }

    func testAnAnimatedReleaseSpringsToThePlace() {
        var fixture = makeFixture()
        rest(&fixture, on: columnA, at: leading(columnA, fixture), kind: .leading)
        release(&fixture, at: 300, velocity: 80, duration: 0.9, motion: .enabled)
        XCTAssertEqual(fixture.state.activeColumnIndex, columnA)
        XCTAssertTrue(fixture.state.hasPendingOffsetAnimation)
        XCTAssertEqual(viewStart(fixture), centred(columnA, fixture), accuracy: 0.5)
        XCTAssertEqual(fixture.state.heldRest, .centred)
    }

    // MARK: A resting place holds

    func testEveryKindOfPlaceSurvivesIdleRelayouts() {
        let places: [(column: Int, start: (StripRestEngineTests, Fixture) -> CGFloat, kind: StripRest.Kind)] = [
            (tile, { $0.centred($0.tile, $1) }, .centred),
            (columnA, { $0.centred($0.columnA, $1) }, .centred),
            (columnB, { $0.trailing($0.columnB, $1) }, .trailing),
            (columnB, { $0.leading($0.columnB, $1) }, .leading),
            (columnD, { $0.centred($0.columnD, $1) }, .centred)
        ]
        for place in places {
            var fixture = makeFixture()
            let start = place.start(self, fixture)
            rest(&fixture, on: place.column, at: start, kind: place.kind)
            for _ in 0 ..< 3 {
                XCTAssertFalse(idlePasses(&fixture), "\(place.column) \(place.kind)")
            }
            XCTAssertEqual(viewStart(fixture), start, accuracy: 0.5)
            XCTAssertEqual(fixture.state.heldRest, place.kind)
        }
    }

    func testAnEndColumnCentredByADragIsNotPulledBackToTheEdge() {
        var fixture = makeFixture()
        rest(&fixture, on: columnA, at: leading(columnA, fixture), kind: .leading)
        release(&fixture, at: -420, velocity: 30, duration: 1.0)
        XCTAssertEqual(viewStart(fixture), centred(tile, fixture), accuracy: 0.5)
        // Without the kind it holds, being at one of its places is enough.
        fixture.state.noteRest(.free)
        XCTAssertFalse(idlePasses(&fixture))
        XCTAssertEqual(viewStart(fixture), centred(tile, fixture), accuracy: 0.5)
    }

    func testTheIdleCorrectionLeavesAStripAtAnyPlaceOfTheActiveColumn() {
        for (column, start) in [
            (columnD, leading(columnD, makeFixture())),
            (tile, centred(tile, makeFixture())),
            (columnB, trailing(columnB, makeFixture()))
        ] {
            var fixture = makeFixture()
            rest(&fixture, on: column, at: start, kind: .free)
            XCTAssertFalse(fixture.engine.correctViewportAfterColumnRemoval(
                context: context(fixture), state: &fixture.state
            ))
            XCTAssertEqual(viewStart(fixture), start, accuracy: 0.5)
        }
    }

    func testTheIdleCorrectionBringsAFreeStripBackInsideTheLimits() {
        var fixture = makeFixture()
        rest(&fixture, on: columnD, at: leading(columnD, fixture) + 40, kind: .free)
        XCTAssertTrue(fixture.engine.correctViewportAfterColumnRemoval(context: context(fixture), state: &fixture.state))
        XCTAssertEqual(viewStart(fixture), centred(columnD, fixture), accuracy: 0.5)
    }

    func testWideningTheActiveColumnKeepsItCentred() throws {
        var fixture = makeFixture()
        rest(&fixture, on: columnA, at: centred(columnA, fixture), kind: .centred)
        XCTAssertTrue(fixture.engine.stepContainerPrimarySpan(
            fixture.columns[columnA], wider: true, context: context(fixture), state: &fixture.state
        ))
        idlePasses(&fixture)
        XCTAssertGreaterThan(spans(fixture)[columnA], 600)
        XCTAssertEqual(viewStart(fixture), centred(columnA, fixture), accuracy: 0.5)
        XCTAssertEqual(fixture.state.heldRest, .centred)
    }

    func testNarrowingTheActiveColumnKeepsItFlushRight() throws {
        var fixture = makeFixture()
        rest(&fixture, on: columnB, at: trailing(columnB, fixture), kind: .trailing)
        XCTAssertTrue(fixture.engine.stepContainerPrimarySpan(
            fixture.columns[columnB], wider: false, context: context(fixture), state: &fixture.state
        ))
        idlePasses(&fixture)
        XCTAssertLessThan(spans(fixture)[columnB], 1100)
        XCTAssertEqual(viewStart(fixture), trailing(columnB, fixture), accuracy: 0.5)
        XCTAssertEqual(fixture.state.heldRest, .trailing)
    }

    func testAWindowOpeningElsewhereLeavesTheColumnCentred() throws {
        var fixture = makeFixture()
        rest(&fixture, on: columnA, at: centred(columnA, fixture), kind: .centred)
        let last = try XCTUnwrap(fixture.window(in: columnD))
        let token = WindowToken(pid: 4_100, windowId: 99)
        _ = fixture.engine.addWindow(token: token, to: fixture.workspaceId, afterSelection: last.id)
        fixture.engine.resolvePrimaryContainerSpans(
            in: fixture.workspaceId, workingFrame: frame, gaps: gap, orientation: .horizontal
        )
        XCTAssertEqual(fixture.columns.count, 6)
        idlePasses(&fixture)
        XCTAssertEqual(viewStart(fixture), centred(columnA, fixture), accuracy: 0.5)
        XCTAssertEqual(fixture.state.heldRest, .centred)
    }

    func testAWindowClosingElsewhereLeavesTheColumnCentred() throws {
        var fixture = makeFixture()
        rest(&fixture, on: columnB, at: centred(columnB, fixture), kind: .centred)
        let selected = fixture.state.selectedNodeId
        fixture.engine.removeWindows(
            [fixture.tokens[0]],
            context: context(fixture),
            state: &fixture.state,
            selectedNodeId: selected,
            removedNodeIds: []
        )
        XCTAssertEqual(fixture.columns.count, 4)
        XCTAssertEqual(fixture.state.selectedNodeId, selected)
        idlePasses(&fixture)
        let active = fixture.state.activeColumnIndex
        XCTAssertTrue(fixture.columns[active].windowNodes.contains { $0.id == selected })
        XCTAssertEqual(viewStart(fixture), centred(active, fixture), accuracy: 0.5)
    }

    // MARK: Focus

    func testSwitchingToAnAppCentresNarrowColumnsAndLeavesAFullWidthOneFlush() throws {
        for (column, expected) in [
            (columnB, { (test: StripRestEngineTests, f: Fixture) in test.centred(test.columnB, f) }),
            (columnD, { (test: StripRestEngineTests, f: Fixture) in test.centred(test.columnD, f) }),
            (columnC, { (test: StripRestEngineTests, f: Fixture) in test.leading(test.columnC, f) })
        ] {
            var fixture = makeFixture()
            rest(&fixture, on: tile, at: leading(tile, fixture), kind: .leading)
            let window = try XCTUnwrap(fixture.window(in: column))
            fixture.state.selectedNodeId = window.id
            fixture.engine.ensureSelectionVisible(
                node: window, context: context(fixture), state: &fixture.state, preference: .centre
            )
            XCTAssertEqual(fixture.state.activeColumnIndex, column)
            XCTAssertEqual(viewStart(fixture), expected(self, fixture), accuracy: 0.5)
            XCTAssertFalse(idlePasses(&fixture))
        }
    }

    func testPickingInOverviewCentresTheColumnWithColumnsHidden() throws {
        var fixture = makeFixture()
        rest(&fixture, on: tile, at: leading(tile, fixture), kind: .leading)
        let window = try XCTUnwrap(fixture.window(in: columnB))
        fixture.state.selectedNodeId = window.id
        fixture.engine.ensureProjectedSelectionVisible(
            node: window, context: context(fixture), state: &fixture.state, animationConfig: nil, preference: .centre
        )
        XCTAssertEqual(fixture.state.activeColumnIndex, columnB)
        XCTAssertEqual(viewStart(fixture), centred(columnB, fixture), accuracy: 0.5)
        XCTAssertEqual(fixture.state.heldRest, .centred)
    }

    func testClickingScrollsOnlyAsFarAsNeeded() throws {
        var fixture = makeFixture()
        rest(&fixture, on: tile, at: leading(tile, fixture), kind: .leading)
        let partlyShown = try XCTUnwrap(fixture.window(in: columnB))
        fixture.state.selectedNodeId = partlyShown.id
        fixture.engine.ensureSelectionVisible(node: partlyShown, context: context(fixture), state: &fixture.state)
        XCTAssertEqual(viewStart(fixture), trailing(columnB, fixture), accuracy: 0.5)
        XCTAssertEqual(fixture.state.heldRest, .trailing)

        let shown = try XCTUnwrap(fixture.window(in: columnA))
        let before = viewStart(fixture)
        fixture.state.selectedNodeId = shown.id
        fixture.engine.ensureSelectionVisible(node: shown, context: context(fixture), state: &fixture.state)
        XCTAssertEqual(fixture.state.activeColumnIndex, columnA)
        XCTAssertEqual(viewStart(fixture), before, accuracy: 0.5)
    }

    func testTheWheelStillMovesOneColumnWithTheMinimalScroll() throws {
        var fixture = makeFixture()
        rest(&fixture, on: columnA, at: leading(columnA, fixture), kind: .leading)
        let current = try XCTUnwrap(fixture.window(in: columnA))
        let next = fixture.engine.focusColumn(
            columnB, currentSelection: current, context: context(fixture), state: &fixture.state
        )
        XCTAssertEqual(next?.id, fixture.window(in: columnB)?.id)
        XCTAssertEqual(fixture.state.activeColumnIndex, columnB)
        XCTAssertEqual(viewStart(fixture), trailing(columnB, fixture), accuracy: 0.5)
    }
}
