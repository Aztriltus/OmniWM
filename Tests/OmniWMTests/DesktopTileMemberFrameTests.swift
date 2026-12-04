// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// A floating window in the desktop tile is as dumb as a tiled window: its frame is always the tile's rectangle plus
/// its stored relative frame, and only a pointer drag or the app resizing its own window changes that.
@MainActor
final class DesktopTileMemberFrameTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 3_000, height: 1_000)
    private let gap: CGFloat = 12
    private lazy var engine: NiriLayoutEngine = {
        let engine = NiriLayoutEngine()
        engine.isMutationSanctioned = true
        return engine
    }()

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 7, windowId: id)
    }

    private func window(_ id: Int) -> NiriWindow {
        engine.findNode(for: token(id), in: workspaceId)!
    }

    private var tile: NiriContainer {
        engine.desktopTile(in: workspaceId)!
    }

    private func open(_ ids: ClosedRange<Int>) {
        for id in ids {
            _ = engine.addWindow(token: token(id), to: workspaceId, afterSelection: nil)
        }
    }

    private func float(_ id: Int, size: CGSize = CGSize(width: 400, height: 300)) {
        engine.addDesktopTileWindow(token: token(id), arrivalSize: size, to: workspaceId)
    }

    private func layout(viewOffset: CGFloat = 0) -> [WindowToken: CGRect] {
        var state = ViewportState()
        state.viewOffset = viewOffset
        return engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap),
            scale: 2,
            orientation: .horizontal
        )
    }

    /// One frame of a tile whose drawn rectangle is `rendered` while its settled rectangle is `canonical`.
    private func tick(canonical: CGRect, rendered: CGRect) -> [WindowToken: CGRect] {
        var result = LayoutResult(frames: [:], hiddenHandles: [:])
        engine.layoutDesktopTile(
            tile,
            windows: tile.windowNodes,
            placement: NiriContainerPlacement(canonicalRect: canonical, renderedRect: rendered, secondarySpanOverride: nil),
            scale: 2,
            screen: workingFrame,
            tileHiddenSide: nil,
            result: &result
        )
        return result.frames
    }

    // MARK: Derived frames

    func testScrollingAwayAndBackAnyNumberOfTimesReturnsTheIdenticalFrame() throws {
        open(1 ... 3)
        float(10)
        _ = layout()
        // Dropped between physical pixels, so any re-reading of the written (rounded) frame would show as drift.
        let rect = try XCTUnwrap(tile.renderedFrame)
        engine.settleDesktopTilePointerMove(
            CGRect(x: rect.minX + 40.3, y: rect.minY + 61.7, width: 400, height: 300), for: token(10), in: workspaceId
        )
        // Laying out never rewrites the stored frame, not even to round it.
        let relative = try XCTUnwrap(window(10).tileFrame)
        let home = try XCTUnwrap(layout()[token(10)])
        XCTAssertEqual(window(10).tileFrame, relative)

        for _ in 0 ..< 10 {
            for offset: CGFloat in [37.5, 300, 1_234.25, 2_900, -180, 611.75] {
                let frame = try XCTUnwrap(layout(viewOffset: offset)[token(10)])
                let rect = try XCTUnwrap(tile.renderedFrame)
                // Rigidly attached: the tile's rectangle as drawn, plus the stored relative frame.
                XCTAssertEqual(frame, DesktopTileGeometry.derived(relative, in: rect, scale: 2))
                XCTAssertEqual(window(10).tileFrame, relative)
            }
            // Bit for bit, not approximately.
            XCTAssertEqual(layout()[token(10)], home)
        }
        XCTAssertEqual(window(10).tileFrame, relative)
    }

    func testEchoesOfOurOwnWritesDuringAndAfterAScrollNeverMoveTheStoredFrame() throws {
        open(1 ... 3)
        float(10)
        _ = layout()
        let relative = try XCTUnwrap(window(10).tileFrame)
        var written: [CGRect] = []
        for offset: CGFloat in stride(from: 0, through: 1_500, by: 125) {
            try written.append(XCTUnwrap(layout(viewOffset: offset)[token(10)]))
        }
        for offset: CGFloat in stride(from: 1_500, through: 0, by: -250) {
            try written.append(XCTUnwrap(layout(viewOffset: offset)[token(10)]))
        }

        // Each frame we wrote comes back, during the scroll and late after it, against any later write.
        let dispositions: [AXFrameObservationDisposition] = [
            .pendingWrite, .matchesOwnFrame, .invalidatesAppliedFrame, .external
        ]
        for echo in written {
            for disposition in dispositions {
                for stripMoving in [true, false] {
                    let decision = DesktopTileMemberObservation.decide(
                        observed: echo, storedSize: relative.size, disposition: disposition,
                        isPointerHeld: false, isStripMoving: stripMoving
                    )
                    if stripMoving || disposition == .pendingWrite || disposition == .matchesOwnFrame {
                        XCTAssertEqual(decision, .ignore, "\(echo) \(disposition)")
                    } else {
                        // A late echo is a move nobody asked for: the derived frame is written again.
                        XCTAssertEqual(decision, .reassert, "\(echo) \(disposition)")
                    }
                    if case let .resize(size) = decision {
                        engine.resizeDesktopTileMember(token(10), to: size, in: workspaceId)
                    }
                }
            }
        }

        XCTAssertEqual(window(10).tileFrame, relative)
        XCTAssertEqual(layout()[token(10)], written.first)
    }

    func testAPointerStillDownIgnoresEveryFrame() {
        let decision = DesktopTileMemberObservation.decide(
            observed: CGRect(x: 5, y: 5, width: 999, height: 999), storedSize: CGSize(width: 400, height: 300),
            disposition: .external, isPointerHeld: true, isStripMoving: false
        )
        XCTAssertEqual(decision, .ignore)
    }

    // MARK: Pointer settlement

    func testAPointerDragSettlesAgainstTheTileAsDrawnAndClamps() throws {
        open(1 ... 1)
        float(10)
        _ = layout()
        let rect = try XCTUnwrap(tile.renderedFrame)
        let inner = DesktopTileFrameGeometry.innerRect(tile: rect)

        let dropped = CGRect(x: rect.minX + 40, y: rect.minY + 50, width: 400, height: 300)
        XCTAssertEqual(engine.settleDesktopTilePointerMove(dropped, for: token(10), in: workspaceId), dropped)
        XCTAssertEqual(window(10).tileFrame, DesktopTileGeometry.relative(dropped, in: rect))
        XCTAssertEqual(layout()[token(10)], dropped)

        let pastTheEdge = CGRect(x: rect.maxX - 100, y: rect.maxY - 100, width: 400, height: 300)
        let settled = try XCTUnwrap(engine.settleDesktopTilePointerMove(pastTheEdge, for: token(10), in: workspaceId))
        XCTAssertEqual(settled, CGRect(x: inner.maxX - 400, y: inner.maxY - 300, width: 400, height: 300))
        XCTAssertEqual(layout()[token(10)], settled)
    }

    // MARK: App-initiated resize

    func testAnAppResizingItsOwnWindowKeepsTheTopLeftCorner() throws {
        open(1 ... 1)
        float(10)
        _ = layout()
        let rect = try XCTUnwrap(tile.renderedFrame)
        let placed = CGRect(x: rect.minX + 40, y: rect.maxY - 60 - 300, width: 400, height: 300)
        engine.settleDesktopTilePointerMove(placed, for: token(10), in: workspaceId)

        let decision = DesktopTileMemberObservation.decide(
            observed: CGRect(x: 900, y: 10, width: 520, height: 410), storedSize: placed.size,
            disposition: .external, isPointerHeld: false, isStripMoving: false
        )
        // The observed position (900, 10) is never taken; only the size.
        XCTAssertEqual(decision, .resize(CGSize(width: 520, height: 410)))
        XCTAssertTrue(engine.resizeDesktopTileMember(token(10), to: CGSize(width: 520, height: 410), in: workspaceId))

        let frame = try XCTUnwrap(layout()[token(10)])
        XCTAssertEqual(frame.minX, placed.minX)
        XCTAssertEqual(frame.maxY, placed.maxY)
        XCTAssertEqual(frame.size, CGSize(width: 520, height: 410))
    }

    func testAnAppGrowingPastTheTileIsPulledBackInside() throws {
        open(1 ... 1)
        float(10)
        _ = layout()
        let rect = try XCTUnwrap(tile.frame)
        let inner = DesktopTileFrameGeometry.innerRect(tile: rect)
        let placed = CGRect(x: inner.maxX - 400, y: inner.maxY - 300, width: 400, height: 300)
        engine.settleDesktopTilePointerMove(placed, for: token(10), in: workspaceId)

        engine.resizeDesktopTileMember(token(10), to: CGSize(width: 600, height: 300), in: workspaceId)

        let frame = try XCTUnwrap(layout()[token(10)])
        XCTAssertEqual(frame, CGRect(x: inner.maxX - 600, y: inner.maxY - 300, width: 600, height: 300))
    }

    // MARK: Tile size changes

    func testANarrowerTileRevalidatesTheRelativeFrameOnce() throws {
        open(1 ... 1)
        float(10)
        tile.width = .proportion(0.5)
        tile.cachedWidth = 0
        _ = layout()
        let wide = try XCTUnwrap(tile.frame)
        let inner = DesktopTileFrameGeometry.innerRect(tile: wide)
        engine.settleDesktopTilePointerMove(
            CGRect(x: inner.maxX - 400, y: inner.maxY - 300, width: 400, height: 300), for: token(10), in: workspaceId
        )

        tile.width = .proportion(1.0 / 3.0)
        tile.cachedWidth = 0
        let frame = try XCTUnwrap(layout()[token(10)])
        let narrow = try XCTUnwrap(tile.frame)
        XCTAssertLessThan(narrow.width, wide.width)
        let narrowInner = DesktopTileFrameGeometry.innerRect(tile: narrow)
        XCTAssertEqual(frame.maxX, narrowInner.maxX, accuracy: 0.5)
        XCTAssertEqual(frame.size, CGSize(width: 400, height: 300))
        let revalidated = try XCTUnwrap(window(10).tileFrame)

        // Settled at the new size: later passes change nothing.
        _ = layout()
        _ = layout(viewOffset: 200)
        XCTAssertEqual(window(10).tileFrame, revalidated)
    }

    func testAWindowOpeningWhileTheTileScrollsIntoViewIsPlacedAgainstTheSettledTile() throws {
        open(1 ... 1)
        engine.addDesktopTileWindow(
            token: token(10), arrivalSize: CGSize(width: 400, height: 300), arrivalOrigin: CGPoint(x: 1_100, y: 400),
            to: workspaceId
        )
        let canonical = CGRect(x: 1_000, y: 0, width: 900, height: 1_000)
        // Drawn far from where it settles: against this rectangle the window's own place would count as outside.
        let rendered = canonical.offsetBy(dx: 1_400, dy: 0)

        _ = tick(canonical: canonical, rendered: rendered)

        let relative = try XCTUnwrap(window(10).tileFrame)
        XCTAssertEqual(relative.minX, 100, accuracy: 20, "kept where it stood, not centred at 250")
    }

    func testNoClampRunsPerAnimationTick() throws {
        open(1 ... 1)
        float(10)
        _ = layout()
        let canonical = try XCTUnwrap(tile.frame)
        let inner = DesktopTileFrameGeometry.innerRect(tile: canonical)
        // Flush against the tile's right edge.
        let flush = CGRect(x: inner.maxX - 400, y: inner.maxY - 300, width: 400, height: 300)
        engine.settleDesktopTilePointerMove(flush, for: token(10), in: workspaceId)
        let relative = try XCTUnwrap(window(10).tileFrame)
        let before = tick(canonical: canonical, rendered: canonical)[token(10)]

        // The tile animates narrower and back while its settled size stays: the window rides on the tile's corner
        // and may hang past the shrinking edge mid-animation, but its stored place never moves.
        let widths: [CGFloat] = [0.95, 0.8, 0.6, 0.45, 0.6, 0.8, 0.95, 1].map { canonical.width * $0 }
        for (step, width) in widths.enumerated() {
            let rendered = CGRect(
                x: canonical.minX + CGFloat(step) * 3, y: canonical.minY, width: width, height: canonical.height
            )
            let frame = try XCTUnwrap(tick(canonical: canonical, rendered: rendered)[token(10)])
            XCTAssertEqual(frame, DesktopTileGeometry.derived(relative, in: rendered, scale: 2))
            XCTAssertEqual(window(10).tileFrame, relative)
        }
        XCTAssertEqual(tick(canonical: canonical, rendered: canonical)[token(10)], before)
    }

    // MARK: Leaving and re-entering the screen

    private func visibility(viewOffset: CGFloat) -> LayoutResult {
        var state = ViewportState()
        state.viewOffset = viewOffset
        return engine.calculateLayoutWithVisibility(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap),
            scale: 2,
            orientation: .horizontal
        )
    }

    func testAWindowWhollyOffScreenIsParkedWhileItsTileIsStillPartlyOnScreen() throws {
        open(1 ... 3)
        float(10)
        _ = layout()
        let rect = try XCTUnwrap(tile.renderedFrame)
        // Near the tile's left edge, so it leaves the screen long before the tile does.
        let placed = CGRect(x: rect.minX + 20, y: rect.minY + 50, width: 300, height: 200)
        engine.settleDesktopTilePointerMove(placed, for: token(10), in: workspaceId)
        let relative = try XCTUnwrap(window(10).tileFrame)

        // Its right edge 10 points past the screen's left edge.
        let gone = visibility(viewOffset: placed.maxX - workingFrame.minX + 10)
        let goneTile = try XCTUnwrap(tile.renderedFrame)
        XCTAssertGreaterThan(goneTile.maxX, workingFrame.minX, "the tile is still partly on screen")
        XCTAssertNil(gone.hiddenHandles[token(1)], "and so is the first tiled column")
        XCTAssertEqual(gone.hiddenHandles[token(10)], .left)
        XCTAssertEqual(gone.frames[token(10)], DesktopTileGeometry.derived(relative, in: goneTile, scale: 2))

        // 10 points on screen: shown where the tile puts it.
        let back = visibility(viewOffset: placed.maxX - workingFrame.minX - 10)
        let backTile = try XCTUnwrap(tile.renderedFrame)
        XCTAssertNil(back.hiddenHandles[token(10)])
        XCTAssertEqual(back.frames[token(10)], DesktopTileGeometry.derived(relative, in: backTile, scale: 2))
        XCTAssertEqual(back.frames[token(10)]?.maxX, workingFrame.minX + 10)
        XCTAssertEqual(window(10).tileFrame, relative)
    }

    func testAScrollAwayAndBackMovesTheWindowWithTheTileAndParksItOnlyWhenWhollyOffScreen() throws {
        open(1 ... 3)
        float(10)
        _ = layout()
        let relative = try XCTUnwrap(window(10).tileFrame)
        let offsets = Array(stride(from: CGFloat(0), through: 4_000, by: 23.5))
        var previous: (frame: CGRect, tile: CGRect)?
        for offset in offsets + offsets.reversed() {
            let result = visibility(viewOffset: offset)
            let rect = try XCTUnwrap(tile.renderedFrame)
            // The tile is laid out where it really is, never tucked to the edge or parked.
            XCTAssertEqual(rect.minX, workingFrame.minX - offset, accuracy: 0.5)
            let derived = DesktopTileGeometry.derived(relative, in: rect, scale: 2)
            let onScreen = derived.maxX > workingFrame.minX && derived.minX < workingFrame.maxX
            let expected = DesktopTileGeometry.placement(relative, in: rect, screen: workingFrame, scale: 2)
            XCTAssertEqual(result.hiddenHandles[token(10)], onScreen ? nil : .left, "at \(offset)")
            XCTAssertEqual(expected.parkedSide, result.hiddenHandles[token(10)], "at \(offset)")
            let written = expected.frame
            if onScreen { XCTAssertEqual(result.frames[token(10)], written, "at \(offset)") }
            if let previous {
                XCTAssertLessThanOrEqual(
                    abs(written.minX - previous.frame.minX), abs(rect.minX - previous.tile.minX) + 0.5, "at \(offset)"
                )
            }
            previous = (written, rect)
            XCTAssertEqual(window(10).tileFrame, relative)
        }
    }

    // MARK: Geometry

    func testRelativeAndAbsoluteAreExactInverses() {
        let tile = CGRect(x: -1_234.5, y: 37.25, width: 812, height: 1_117)
        let frame = CGRect(x: -1_100, y: 400.5, width: 333.5, height: 250)
        XCTAssertEqual(DesktopTileGeometry.absolute(DesktopTileGeometry.relative(frame, in: tile), in: tile), frame)
        let moved = tile.offsetBy(dx: 2_000, dy: -15)
        XCTAssertEqual(
            DesktopTileGeometry.absolute(DesktopTileGeometry.relative(frame, in: tile), in: moved),
            frame.offsetBy(dx: 2_000, dy: -15)
        )
    }
}
