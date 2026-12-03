// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Overview's outcome preview: a drop solved inside `withHypothesis` must equal the same drop committed, and must
/// leave the strip exactly as it found it.
@MainActor
final class NiriOverviewOutcomeTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 3_000, height: 1_000)
    private let gap: CGFloat = 12
    private var engine = NiriLayoutEngine()

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 9, windowId: id)
    }

    /// Columns [1, 2] [3] [4] [tile: 10, 11] [5], laid out once so every window has a frame.
    private func makeStrip() {
        engine = NiriLayoutEngine()
        for id in 1 ... 5 {
            _ = engine.addWindow(token: token(id), to: workspaceId, afterSelection: nil, focusedToken: nil)
        }
        engine.addDesktopTileWindow(
            token: token(10), arrivalSize: CGSize(width: 400, height: 300), to: workspaceId, focusedToken: token(4)
        )
        engine.addDesktopTileWindow(
            token: token(11), arrivalSize: CGSize(width: 300, height: 200), to: workspaceId, focusedToken: token(4)
        )
        var state = ViewportState()
        let window2 = engine.findNode(for: token(2), in: workspaceId)!
        let window1 = engine.findNode(for: token(1), in: workspaceId)!
        XCTAssertTrue(engine.insertWindowByMove(
            sourceWindowId: window2.id, targetWindowId: window1.id, position: .after,
            context: context, state: &state
        ))
        _ = layout()
    }

    private var context: NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: workspaceId, motion: .disabled, workingFrame: workingFrame, gaps: gap, orientation: .horizontal
        )
    }

    @discardableResult
    private func layout(_ state: ViewportState = ViewportState()) -> [WindowToken: CGRect] {
        engine.calculateLayout(
            state: state, workspaceId: workspaceId, monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap), scale: 1, orientation: .horizontal
        )
    }

    private func overview(_ state: ViewportState) -> NiriOverviewWorkspaceSnapshot? {
        engine.overviewSnapshot(
            for: workspaceId,
            state: state,
            geometry: NiriLayoutGeometry(
                workingArea: WorkingAreaContext(workingFrame: workingFrame, viewFrame: workingFrame, scale: 1),
                gaps: LayoutGaps(horizontal: gap, vertical: gap),
                orientation: .horizontal
            )
        )
    }

    /// Everything about the strip a drop can change: which column object holds which windows, in what order, with
    /// what sizing, tab and tile state.
    private struct Fingerprint: Equatable {
        let columns: [ObjectIdentifier]
        let windows: [[WindowToken]]
        let sizing: [NiriColumnSizing]
        let display: [String]
        let active: [Int]
        let tileFrames: [WindowToken: CGRect]
        let manualWidthColumnCount: Int?
    }

    private func fingerprint() -> Fingerprint {
        let columns = engine.columns(in: workspaceId)
        var tileFrames: [WindowToken: CGRect] = [:]
        for column in columns where column.isDesktopTile {
            for window in column.windowNodes { tileFrames[window.token] = window.tileFrame }
        }
        return Fingerprint(
            columns: columns.map(ObjectIdentifier.init),
            windows: columns.map { $0.windowNodes.map(\.token) },
            sizing: columns.map { NiriColumnSizing($0, engine: engine) },
            display: columns.map { "\($0.displayMode)/\($0.isDesktopTile)" },
            active: columns.map(\.activeTileIdx),
            tileFrames: tileFrames,
            manualWidthColumnCount: engine.ensureState(for: workspaceId).manualWidthColumnCount
        )
    }

    private func hypothesis(_ drop: NiriOverviewDrop, dragging id: Int) -> NiriOverviewWorkspaceSnapshot? {
        var state = ViewportState()
        return engine.withHypothesis(in: workspaceId) {
            guard engine.performOverviewDrop(drop, token: token(id), context: context, state: &state) else {
                return nil
            }
            return overview(state)
        }
    }

    private func commit(_ drop: NiriOverviewDrop, dragging id: Int) -> NiriOverviewWorkspaceSnapshot? {
        var state = ViewportState()
        guard engine.performOverviewDrop(drop, token: token(id), context: context, state: &state) else { return nil }
        return overview(state)
    }

    private let tilePlace = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.25)

    private var cases: [(drop: NiriOverviewDrop, dragging: Int)] {
        [
            (.newColumn(before: token(1)), 3),
            (.newColumn(before: nil), 1),
            (.newColumn(before: token(5)), 2),
            (.beside(target: token(4), position: .before), 3),
            (.beside(target: token(1), position: .after), 5),
            (.beside(target: token(3), position: .before), 2),
            (.desktopTile(relativeFrame: tilePlace), 4),
            (.desktopTile(relativeFrame: tilePlace), 1),
            (.desktopTile(relativeFrame: tilePlace), 10),
            (.newColumn(before: token(3)), 10),
            (.beside(target: token(5), position: .after), 11)
        ]
    }

    func testTheSolvedOutcomeEqualsTheCommittedDrop() throws {
        for (drop, dragged) in cases {
            makeStrip()
            let solved = try XCTUnwrap(hypothesis(drop, dragging: dragged), "\(drop) of \(dragged)")
            let committed = try XCTUnwrap(commit(drop, dragging: dragged), "\(drop) of \(dragged)")
            XCTAssertEqual(solved, committed, "\(drop) of \(dragged)")
        }
    }

    func testSolvingLeavesTheStripAsItWas() throws {
        for (drop, dragged) in cases {
            makeStrip()
            let before = fingerprint()
            let overviewBefore = overview(ViewportState())
            let frames = layout()
            _ = try XCTUnwrap(hypothesis(drop, dragging: dragged), "\(drop) of \(dragged)")
            XCTAssertEqual(fingerprint(), before, "\(drop) of \(dragged)")
            XCTAssertEqual(overview(ViewportState()), overviewBefore, "\(drop) of \(dragged)")
            XCTAssertEqual(layout(), frames, "\(drop) of \(dragged)")
        }
    }

    func testSolvingManyTargetsInARowThenCommittingTheLastMatchesItsPreview() throws {
        makeStrip()
        for (drop, dragged) in cases { _ = hypothesis(drop, dragging: dragged) }
        let last = NiriOverviewDrop.beside(target: token(4), position: .after)
        let solved = try XCTUnwrap(hypothesis(last, dragging: 1))
        XCTAssertEqual(commit(last, dragging: 1), solved)
    }

    func testTheOutcomeShowsTheDropAndTheCommitLandsIt() throws {
        makeStrip()
        let solved = try XCTUnwrap(hypothesis(.newColumn(before: token(1)), dragging: 3))
        XCTAssertEqual(solved.columns.first?.tiles.map(\.token), [token(3)])
        XCTAssertEqual(engine.columns(in: workspaceId).first?.windowNodes.map(\.token), [token(1), token(2)])
        _ = commit(.newColumn(before: token(1)), dragging: 3)
        XCTAssertEqual(engine.columns(in: workspaceId).first?.windowNodes.map(\.token), [token(3)])
    }

    func testADropOntoTheWindowItselfIsRefused() {
        makeStrip()
        XCTAssertNil(hypothesis(.beside(target: token(3), position: .after), dragging: 3))
        XCTAssertNil(hypothesis(.beside(target: token(10), position: .after), dragging: 3))
    }
}
