// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

@MainActor
final class OverviewDragSession {
    private weak var overview: OverviewController?
    private let projection: OverviewViewportProjection
    private let overviewSnapshot: OverviewSnapshot
    private let windowSession: OverviewWindowSession
    private let structuralActions: OverviewStructuralActions
    private let mutationSession: OverviewMutationSession
    private var dragSession: OverviewStructuralActions.DragSession?
    private var dragged: OverviewDraggedWindow?
    /// The drop whose outcome is shown, and that outcome; solved again only when the drop changes.
    private var shownDrop: NiriOverviewDrop?
    private var shownOutcome: NiriOverviewWorkspaceSnapshot?
    private var solvedDrop: NiriOverviewDrop?
    private var floatingDrop: (workspaceId: WorkspaceDescriptor.ID, frame: CGRect)?
    /// The strip as it was when the drag began: every target is resolved against it.
    private var scene: OverviewDropScene?
    /// The zone shown now, held until the pointer is clearly inside another.
    private var shownZone: OverviewDropZone?
    /// The desktop tile being dragged like a column, with where it and its windows were when the drag began.
    private var tileDrag: TileDrag?

    private struct TileDrag {
        let workspaceId: WorkspaceDescriptor.ID
        let monitorId: Monitor.ID
        let start: CGPoint
        let frame: CGRect
        let members: [WindowHandle: CGRect]
    }

    private var state: OverviewState {
        overview?.state ?? .closed
    }

    private var windowFacts: OverviewWindowFacts {
        structuralActions.windowFacts
    }

    var isActive: Bool {
        dragSession != nil || tileDrag != nil
    }

    var draggedHandle: WindowHandle? {
        dragSession?.handle
    }

    init(
        projection: OverviewViewportProjection,
        snapshot: OverviewSnapshot,
        windowSession: OverviewWindowSession,
        structuralActions: OverviewStructuralActions,
        mutationSession: OverviewMutationSession
    ) {
        self.projection = projection
        overviewSnapshot = snapshot
        self.windowSession = windowSession
        self.structuralActions = structuralActions
        self.mutationSession = mutationSession
    }

    func connect(overview: OverviewController) {
        self.overview = overview
    }

    func reset() {
        endSession()
        projection.dragArrangement = nil
        NSCursor.arrow.set()
    }

    private func endSession() {
        dragSession = nil
        dragged = nil
        shownDrop = nil
        shownOutcome = nil
        solvedDrop = nil
        floatingDrop = nil
        scene = nil
        shownZone = nil
        tileDrag = nil
    }

    func beginDrag(on monitorId: Monitor.ID, handle: WindowHandle, startPoint: CGPoint) {
        guard case .open = state else { return }
        guard let entry = windowFacts.visibleManagedEntry(for: handle),
              windowFacts.isStructurallyMutable(entry),
              let layout = projection.layoutsByMonitor[monitorId],
              let window = layout.window(for: handle)
        else { return }

        projection.activeInteractionMonitorId = monitorId
        dragSession = OverviewStructuralActions.DragSession(
            handle: handle,
            windowId: entry.windowId,
            workspaceId: entry.workspaceId,
            monitorId: monitorId,
            startPoint: startPoint
        )
        let frame = window.overviewFrame
        let point = layoutPoint(startPoint, in: layout)
        let tileSize = entry.isDesktopTileMember
            ? frame.size
            : CGSize(
                width: window.originalFrame.width * window.contentScale,
                height: window.originalFrame.height * window.contentScale
            )
        dragged = OverviewDraggedWindow(
            handle: handle,
            tileSize: tileSize.hasFinitePositiveDimensions() ? tileSize : frame.size,
            grab: CGPoint(
                x: frame.width > 0 ? ((point.x - frame.minX) / frame.width).clamped(to: 0 ... 1) : 0.5,
                y: frame.height > 0 ? ((point.y - frame.minY) / frame.height).clamped(to: 0 ... 1) : 0.5
            )
        )
        scene = layout.dropScene(for: entry.workspaceId)
        projection.dragArrangement = OverviewDragArrangement(
            monitorId: monitorId, dragged: handle, frames: [:], draggedFrame: frame
        )
        NSCursor.closedHand.set()
        overview?.dragDidChange()
        updateDrag(on: monitorId, at: startPoint)
    }

    func updateDrag(on originMonitorId: Monitor.ID, at originPoint: CGPoint) {
        guard case .open = state else {
            cancelDrag()
            return
        }
        guard dragSession != nil else { return }
        let (monitorId, point) = projection.pointerLocation(from: originPoint, on: originMonitorId)
        projection.activeInteractionMonitorId = monitorId
        refresh(on: monitorId, at: point, resolvingAgain: true)
    }

    func endDrag(on originMonitorId: Monitor.ID, at originPoint: CGPoint) {
        guard case .open = state else {
            cancelDrag()
            return
        }
        guard let session = dragSession else { return }
        let (monitorId, point) = projection.pointerLocation(from: originPoint, on: originMonitorId)
        projection.activeInteractionMonitorId = monitorId
        refresh(on: monitorId, at: point, resolvingAgain: true, exact: true)
        let drop = shownDrop
        let outcome = shownOutcome
        let floating = floatingDrop
        endSession()
        NSCursor.arrow.set()
        overview?.dragDidChange()

        if let floating {
            projection.dragArrangement = nil
            let mutation = StructuralMutation(
                sourceWorkspaceId: session.workspaceId,
                destinationWorkspaceId: floating.workspaceId,
                selectedHandle: session.handle,
                scrollWorkspaceId: nil
            )
            mutationSession.completeStructuralMutation(mutation, floatingPlacement: floating.frame)
            updateWindowDisplays(.structural)
            return
        }
        guard let drop, outcome != nil, var arrangement = projection.dragArrangement,
              let slot = arrangement.frames[session.handle]
        else {
            cancelArrangement()
            return
        }
        // The dragged window settles into its slot; the committed layout that follows is the same arrangement.
        arrangement.draggedFrame = slot
        projection.dragArrangement = arrangement
        updateWindowDisplays(.structural)
        switch structuralActions.performOverviewDrop(session: session, drop: drop) {
        case let .changed(mutation):
            mutationSession.completeStructuralMutation(mutation)
        case let .placedFloating(mutation, frame):
            mutationSession.completeStructuralMutation(mutation, floatingPlacement: frame)
        case .unchanged:
            cancelArrangement()
        }
    }

    func cancelDrag() {
        let wasActive = isActive
        endSession()
        NSCursor.arrow.set()
        if wasActive { overview?.dragDidChange() }
        cancelArrangement()
    }

    private func cancelArrangement() {
        guard projection.dragArrangement != nil else { return }
        projection.dragArrangement = nil
        updateWindowDisplays(.structural)
    }

    private func updateWindowDisplays(_ update: OverviewLayoutUpdate) {
        windowSession.updateWindowDisplays(state: state, update: update)
    }

    private func layoutPoint(_ point: CGPoint, in layout: OverviewLayout) -> CGPoint {
        CGPoint(x: point.x, y: point.y + layout.scrollOffset)
    }

    /// Follows the pointer: re-resolves the drop, solves the outcome only when the drop changed, and moves the dragged
    /// window to the pointer at the size it would get.
    private func refresh(
        on monitorId: Monitor.ID,
        at point: CGPoint,
        resolvingAgain: Bool,
        exact: Bool = false
    ) {
        guard let session = dragSession, let dragged,
              let layout = projection.layoutsByMonitor[monitorId],
              let entry = windowFacts.visibleManagedEntry(for: session.handle),
              entry.workspaceId == session.workspaceId
        else { return }
        let pointer = layoutPoint(point, in: layout)
        var arrangement = projection.dragArrangement
            ?? OverviewDragArrangement(monitorId: monitorId, dragged: session.handle, frames: [:], draggedFrame: .zero)

        if entry.mode == .floating, !entry.isDesktopTileMember {
            // A window floating outside the tile is placed where it is dropped; nothing else moves.
            let size = (windowFacts.floatingPreviewFrame(for: entry) ?? overviewSnapshot.windows[session.handle]?.frame)?
                .size
            floatingDrop = size.flatMap { size in
                guard let monitor = structuralActions.wmController?.workspaceManager.monitor(byId: monitorId) else {
                    return nil
                }
                return layout.floatingDropFrame(at: point, size: size, monitor: monitor)
            }
            let current = layout.window(for: session.handle)?.overviewFrame.size ?? .zero
            arrangement.draggedFrame = frame(of: current, at: pointer, grab: dragged.grab)
            projection.dragArrangement = arrangement
            windowSession.moveDraggedWindow(session.handle, to: arrangement.draggedFrame, on: monitorId)
            return
        }

        var solved = false
        if resolvingAgain {
            let target = scene.flatMap {
                OverviewDropResolver.resolve(at: pointer, dragging: dragged, in: $0, previous: shownZone)
            }
            shownZone = target?.zone
            let drop = target?.drop
            // A drop is solved again only when it would arrange the strip differently, or, on release, when the
            // exact place inside the desktop tile moved since the last solve.
            let changed = Self.solveKey(drop) != Self.solveKey(shownDrop) || drop != nil && shownOutcome == nil
            if changed || exact && drop != solvedDrop {
                shownOutcome = drop.flatMap { solveOutcome($0, token: session.handle.token, in: session.workspaceId) }
                shownDrop = shownOutcome == nil ? nil : drop
                solvedDrop = shownDrop
                solved = true
            } else if drop != nil {
                shownDrop = drop
            }
        }
        if solved {
            arrangement.frames = shownOutcome.flatMap {
                projection.outcomeFrames(on: monitorId, workspaceId: session.workspaceId, outcome: $0)
            } ?? [:]
        }

        let size: CGSize
        if case .desktopTile = shownDrop {
            size = dragged.tileSize
        } else {
            size = arrangement.frames[session.handle]?.size
                ?? layout.window(for: session.handle)?.overviewFrame.size ?? .zero
        }
        arrangement.draggedFrame = frame(of: size, at: pointer, grab: dragged.grab)
        projection.dragArrangement = arrangement
        if solved {
            // Every window springs, from wherever it is drawn now, to its place in the new outcome.
            updateWindowDisplays(.structural)
        } else {
            windowSession.moveDraggedWindow(session.handle, to: arrangement.draggedFrame, on: monitorId)
        }
    }

    /// Picks up the desktop tile by its empty space: it moves like a column, the others part to make room.
    func beginTileDrag(on monitorId: Monitor.ID, at startPoint: CGPoint) {
        guard case .open = state, !isActive,
              let layout = projection.layoutsByMonitor[monitorId],
              let (workspaceId, tile) = layout.desktopTileColumn(at: layoutPoint(startPoint, in: layout))
        else { return }
        projection.activeInteractionMonitorId = monitorId
        var members: [WindowHandle: CGRect] = [:]
        for handle in tile.windowHandles {
            if let window = layout.window(for: handle) { members[handle] = window.overviewFrame }
        }
        tileDrag = TileDrag(
            workspaceId: workspaceId, monitorId: monitorId, start: layoutPoint(startPoint, in: layout),
            frame: tile.frame, members: members
        )
        scene = layout.dropScene(for: workspaceId)
        projection.dragArrangement = OverviewDragArrangement(
            monitorId: monitorId, dragged: nil, frames: [:], draggedFrame: .zero,
            tileFrame: tile.frame, tileMembers: members
        )
        NSCursor.closedHand.set()
        overview?.dragDidChange()
        updateTileDrag(at: startPoint)
    }

    func updateTileDrag(at point: CGPoint, exact: Bool = false) {
        guard case .open = state else {
            cancelDrag()
            return
        }
        guard let drag = tileDrag, let layout = projection.layoutsByMonitor[drag.monitorId],
              var arrangement = projection.dragArrangement
        else { return }
        let pointer = layoutPoint(point, in: layout)
        let target = scene.flatMap { OverviewDropResolver.resolveTileMove(at: pointer, in: $0, previous: shownZone) }
        shownZone = target?.zone
        let drop = target?.drop
        var solved = false
        if drop != shownDrop || exact && drop != nil && shownOutcome == nil {
            shownOutcome = drop.flatMap { solveOutcome($0, token: nil, in: drag.workspaceId) }
            shownDrop = shownOutcome == nil ? nil : drop
            arrangement.frames = shownOutcome.flatMap {
                projection.outcomeFrames(on: drag.monitorId, workspaceId: drag.workspaceId, outcome: $0)
            } ?? [:]
            solved = true
        }
        let delta = CGPoint(x: pointer.x - drag.start.x, y: pointer.y - drag.start.y)
        arrangement.tileFrame = drag.frame.offsetBy(dx: delta.x, dy: delta.y)
        arrangement.tileMembers = drag.members.mapValues { $0.offsetBy(dx: delta.x, dy: delta.y) }
        projection.dragArrangement = arrangement
        updateWindowDisplays(solved ? .structural : .preserve)
    }

    func endTileDrag(at point: CGPoint) {
        guard let drag = tileDrag else { return }
        updateTileDrag(at: point, exact: true)
        let drop = shownDrop
        let committed = drop.map {
            structuralActions.wmController?.niriLayoutHandler
                .commitOverviewDrop($0, token: nil, in: drag.workspaceId) == true
        } ?? false
        endSession()
        NSCursor.arrow.set()
        overview?.dragDidChange()
        guard committed else {
            cancelArrangement()
            return
        }
        // The tile settles into its slot in the outcome; the committed layout that follows is the same.
        if var arrangement = projection.dragArrangement {
            arrangement.tileFrame = nil
            arrangement.tileMembers = [:]
            projection.dragArrangement = arrangement
            updateWindowDisplays(.structural)
        }
        mutationSession.completeColumnMove(in: drag.workspaceId)
    }

    private func solveOutcome(
        _ drop: NiriOverviewDrop,
        token: WindowToken?,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> NiriOverviewWorkspaceSnapshot? {
        guard let handler = structuralActions.wmController?.niriLayoutHandler else { return nil }
        let interval = OverviewSignposts.beginSolve()
        let start = CACurrentMediaTime()
        let outcome = handler.overviewDropOutcome(drop, token: token, in: workspaceId)
            .flatMap(windowFacts.cachedNiriSnapshot)
        overview?.recorder.solve(milliseconds: (CACurrentMediaTime() - start) * 1000)
        OverviewSignposts.end(interval)
        return outcome
    }

    /// Two drops with the same key produce the same arrangement of the other windows: moving inside the desktop tile
    /// only moves the dragged window, so it needs no new solve.
    static func solveKey(_ drop: NiriOverviewDrop?) -> NiriOverviewDrop? {
        guard let drop else { return nil }
        if case .desktopTile = drop { return .desktopTile(relativeFrame: .zero) }
        return drop
    }

    private func frame(of size: CGSize, at pointer: CGPoint, grab: CGPoint) -> CGRect {
        CGRect(
            x: pointer.x - size.width * grab.x,
            y: pointer.y - size.height * grab.y,
            width: size.width,
            height: size.height
        )
    }
}
