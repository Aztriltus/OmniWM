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
        engine.addDesktopTileWindow(token: token(10), arrivalSize: CGSize(width: 400, height: 300), to: workspaceId)
        engine.addDesktopTileWindow(token: token(11), arrivalSize: CGSize(width: 300, height: 200), to: workspaceId)
        // The tile opens first at the narrowest width; this strip has it after 4 at the opening width.
        let tile = engine.desktopTile(in: workspaceId)!
        engine.root(for: workspaceId)!.insertChild(tile, at: 4)
        tile.width = .proportion(CGFloat(engine.screenProfile(in: workspaceId).openingWidth.value))
        tile.presetWidthIdx = engine.screenProfile(in: workspaceId).widths.firstIndex(
            of: engine.screenProfile(in: workspaceId).openingWidth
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
            (.newColumn(before: token(10)), 10),
            (.newColumn(before: token(10)), 11),
            (.beside(target: token(5), position: .after), 11),
            (.newColumnBeforeDesktopTile, 3),
            (.newColumnBeforeDesktopTile, 1),
            (.moveDesktopTile(before: token(1)), 1),
            (.moveDesktopTile(before: nil), 1),
            (.moveDesktopTile(before: token(3)), 4)
        ]
    }

    /// The preview is drawn by the Overview fit rule; the same rule applied to the committed strip draws every card
    /// in the same place, so the drop lands exactly as previewed.
    func testTheFittedPreviewEqualsTheFittedCommittedStrip() throws {
        let area = OverviewFitLayout.area(in: CGRect(x: 0, y: 0, width: 1_512, height: 982), topInset: 32)
        for (drop, dragged) in cases {
            makeStrip()
            let solved = try XCTUnwrap(hypothesis(drop, dragging: dragged), "\(drop) of \(dragged)")
            let committed = try XCTUnwrap(commit(drop, dragging: dragged), "\(drop) of \(dragged)")
            let preview = OverviewFitLayout.place(solved, in: area)
            XCTAssertFalse(preview.tiles.isEmpty, "\(drop) of \(dragged)")
            XCTAssertEqual(preview, OverviewFitLayout.place(committed, in: area), "\(drop) of \(dragged)")
        }
    }

    func testANewColumnBetweenTwoOthersPartsThemInThePreview() throws {
        let area = OverviewFitLayout.area(in: CGRect(x: 0, y: 0, width: 1_512, height: 982))
        makeStrip()
        let before = OverviewFitLayout.place(try XCTUnwrap(overview(ViewportState())), in: area)
        let solved = try XCTUnwrap(hypothesis(.newColumn(before: token(4)), dragging: 1))
        let after = OverviewFitLayout.place(solved, in: area)
        XCTAssertEqual(after.columns.count, before.columns.count + 1)
        let dragged = try XCTUnwrap(after.tiles[token(1)])
        let left = try XCTUnwrap(after.tiles[token(3)])
        let right = try XCTUnwrap(after.tiles[token(4)])
        // Reading order: 3, then the dragged window, then 4 (on the same line or wrapped onto the next).
        XCTAssertTrue(left.maxX <= dragged.minX || left.minY > dragged.maxY)
        XCTAssertTrue(dragged.maxX <= right.minX || dragged.minY > right.maxY)
    }

    func testTheDesktopTileMovesLikeAColumn() throws {
        makeStrip()
        let solved = try XCTUnwrap(hypothesis(.moveDesktopTile(before: token(1)), dragging: 1))
        XCTAssertTrue(solved.columns.first?.isDesktopTile == true)
        _ = commit(.moveDesktopTile(before: nil), dragging: 1)
        XCTAssertTrue(engine.columns(in: workspaceId).last?.isDesktopTile == true)
        // Beside where it already is, nothing moves.
        makeStrip()
        XCTAssertNil(hypothesis(.moveDesktopTile(before: token(5)), dragging: 1))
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

    // MARK: A column keeps its width

    private func column(of id: Int) -> NiriContainer {
        engine.findColumn(containing: engine.findNode(for: token(id), in: workspaceId)!, in: workspaceId)!
    }

    func testAColumnHoldingOnlyTheDraggedWindowKeepsItsWidth() {
        for fullWidth in [false, true] {
            makeStrip()
            let source = column(of: 3)
            source.width = .proportion(2.0 / 3.0)
            source.presetWidthIdx = 2
            source.savedWidth = fullWidth ? .proportion(0.5) : nil
            source.isFullWidth = fullWidth
            source.hasManualSingleWindowWidthOverride = true
            let sizing = engine.containerSizingState(for: source)
            let opening = engine.containerSizingState(for: column(of: 5))
            XCTAssertNotEqual(sizing.width, opening.width)

            XCTAssertNotNil(commit(.newColumn(before: token(1)), dragging: 3))

            let moved = column(of: 3)
            XCTAssertEqual(engine.containerSizingState(for: moved), sizing, "full width: \(fullWidth)")
            XCTAssertTrue(engine.columns(in: workspaceId).first === moved)
        }
    }

    func testAWindowPulledOutOfASharedColumnOpensAtTheOpeningWidth() {
        makeStrip()
        column(of: 1).width = .proportion(2.0 / 3.0)
        column(of: 1).isFullWidth = true
        let opening = engine.containerSizingState(for: column(of: 5))

        XCTAssertNotNil(commit(.newColumn(before: token(5)), dragging: 2))

        XCTAssertEqual(engine.containerSizingState(for: column(of: 2)), opening)
        XCTAssertTrue(column(of: 1).isFullWidth, "the column it left is untouched")
    }

    // MARK: The gap left of the desktop tile

    func testTheFirstFloatingWindowDroppedLeftOfTheTileLandsLeftOfIt() {
        makeStrip()
        XCTAssertEqual(column(of: 10).windowNodes.map(\.token), [token(10), token(11)])

        XCTAssertNotNil(commit(.newColumn(before: token(10)), dragging: 10))

        XCTAssertEqual(
            engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) },
            [[token(1), token(2)], [token(3)], [token(4)], [token(10)], [token(11)], [token(5)]]
        )
        XCTAssertTrue(engine.columns(in: workspaceId)[4].isDesktopTile)
        XCTAssertFalse(engine.columns(in: workspaceId)[3].isDesktopTile)
    }

    func testTheOnlyFloatingWindowDroppedLeftOfTheTileTakesTheTilesPlace() {
        makeStrip()
        let remaining = engine.findNode(for: token(11), in: workspaceId)!
        engine.moveOutOfDesktopTile(remaining, in: workspaceId)
        XCTAssertEqual(column(of: 10).windowNodes.map(\.token), [token(10)])
        XCTAssertTrue(column(of: 10).isDesktopTile)

        XCTAssertNotNil(commit(.newColumn(before: token(10)), dragging: 10))

        let order = engine.columns(in: workspaceId).flatMap { $0.windowNodes.map(\.token.windowId) }
        XCTAssertEqual(order, [1, 2, 3, 4, 10, 11, 5])
        XCTAssertFalse(column(of: 10).isDesktopTile)
    }

    // MARK: Nothing leaks out of a what-if

    /// Every property of every node, as text, so a field the restore forgets shows up as a changed line.
    private func dump() -> [String] {
        func animation(_ move: MoveAnimation?) -> String {
            move.map { "move(\(ObjectIdentifier($0.animation).hashValue), \($0.fromOffset))" } ?? "nil"
        }
        func spring(_ spring: SpringAnimation?) -> String {
            spring.map { "spring(\(ObjectIdentifier($0).hashValue))" } ?? "nil"
        }
        guard let root = engine.root(for: workspaceId) else { return [] }
        var lines = ["root \(root.children.map(\.id.uuid))"]
        for column in root.columns {
            lines.append("""
            column \(column.id.uuid) children=\(column.children.map(\.id.uuid)) size=\(column.size) \
            frame=\(String(describing: column.frame)) rendered=\(String(describing: column.renderedFrame)) \
            mode=\(column.displayMode) tile=\(column.isDesktopTile) active=\(column.activeTileIdx) \
            width=\(column.width) cachedWidth=\(column.cachedWidth) preset=\(String(describing: column.presetWidthIdx)) \
            full=\(column.isFullWidth) saved=\(String(describing: column.savedWidth)) \
            manualW=\(column.hasManualSingleWindowWidthOverride) dropSpace=\(column.isLiveDropSpace) \
            slot=\(String(describing: column.liveSlotSpan)) home=\(column.isLiveHomeSpot) \
            leading=\(column.growsTowardLeadingEdge) centre=\(String(describing: column.centreCycle)) \
            beforeFull=\(String(describing: column.spanBeforeFull)) peekCap=\(String(describing: column.edgePeekCap)) \
            peekRoom=\(String(describing: column.stripEndPeekRoom)) height=\(column.height) \
            cachedHeight=\(column.cachedHeight) fullH=\(column.isFullHeight) \
            savedH=\(String(describing: column.savedHeight)) manualH=\(column.hasManualSingleWindowHeightOverride) \
            move=\(animation(column.moveAnimation)) wAnim=\(spring(column.widthAnimation)) \
            hAnim=\(spring(column.heightAnimation)) parked=\(column.isParked) \
            targetW=\(String(describing: column.targetWidth)) targetH=\(String(describing: column.targetHeight)) \
            fitW=\(String(describing: column.fittedWidth)) fitH=\(String(describing: column.fittedHeight)) \
            hidden=\(String(describing: column.edgeHiddenFrame))
            """)
            for window in column.windowNodes {
                lines.append("""
                window \(window.token.windowId) parent=\(String(describing: window.parent?.id.uuid)) \
                size=\(window.size) frame=\(String(describing: window.frame)) \
                rendered=\(String(describing: window.renderedFrame)) sizing=\(window.sizingMode) \
                height=\(window.height) saved=\(String(describing: window.savedHeight)) width=\(window.windowWidth) \
                constraints=\(window.constraints) hints=\(window.packingHints) \
                liveSpan=\(String(describing: window.liveSpanOverride)) \
                deferred=\(String(describing: window.deferredMinimumOrientation)) \
                resolvedH=\(String(describing: window.resolvedHeight)) \
                resolvedW=\(String(describing: window.resolvedWidth)) \
                fixedH=\(window.heightFixedByConstraint) fixedW=\(window.widthFixedByConstraint) \
                focused=\(String(describing: window.lastFocusedTime)) tile=\(String(describing: window.tileFrame)) \
                arrival=\(String(describing: window.tileArrivalSize)) hiddenTab=\(window.isHiddenInTabbedMode) \
                x=\(animation(window.moveXAnimation)) y=\(animation(window.moveYAnimation)) \
                hAnim=\(animation(window.heightAnimation)) wAnim=\(animation(window.widthAnimation))
                """)
            }
        }
        let state = engine.ensureState(for: workspaceId)
        lines.append("""
        state manualW=\(String(describing: state.manualWidthColumnCount)) \
        manualH=\(String(describing: state.manualHeightColumnCount)) \
        shrink=\(state.shrinkToFitColumnIds.map(\.uuid).sorted { $0.uuidString < $1.uuidString }) \
        autoFit=\(state.autoFitRequested)
        """)
        return lines
    }

    func testEveryDropKindLeavesEveryPropertyOfEveryNodeAsItWas() throws {
        for (drop, dragged) in cases {
            makeStrip()
            // A strip with state worth keeping: a manual width, full width, tabs, and measured sizes.
            column(of: 3).width = .proportion(2.0 / 3.0)
            column(of: 4).isFullWidth = true
            column(of: 4).savedWidth = .proportion(0.5)
            column(of: 5).displayMode = .tabbed
            for node in engine.root(for: workspaceId)!.allWindows {
                node.resolvedWidth = 321
                node.resolvedHeight = 123
                node.heightFixedByConstraint = true
                node.widthFixedByConstraint = true
            }
            let before = dump()
            XCTAssertGreaterThan(before.count, 8)

            _ = try XCTUnwrap(hypothesis(drop, dragging: dragged), "\(drop) of \(dragged)")

            let after = dump()
            XCTAssertEqual(after.count, before.count, "\(drop) of \(dragged)")
            for (index, line) in before.enumerated() where after.indices.contains(index) && after[index] != line {
                XCTFail("\(drop) of \(dragged) changed\n  was \(line)\n  now \(after[index])")
            }
        }
    }
}
