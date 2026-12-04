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
    /// Decides which target is shown, from the pointer and the arrangement drawn now.
    private var tracker: OverviewDropTracker?
    /// The strip as it was when the drag began, and as it is drawn now (the shown outcome), without the dragged item.
    private var originScene: OverviewDropScene?
    private var displayedScene: OverviewDropScene?
    /// The drop whose outcome is drawn now, and that outcome.
    private var solvedDrop: NiriOverviewDrop?
    private var shownOutcome: NiriOverviewWorkspaceSnapshot?
    private var floatingDrop: (workspaceId: WorkspaceDescriptor.ID, frame: CGRect)?
    /// The last pointer position, sampled again when a waiting target's dwell is due.
    private var lastPointer: (monitorId: Monitor.ID, point: CGPoint)?
    private var dwellCheck: Task<Void, Never>?
    /// The desktop tile being dragged like a column, with where it and its windows were when the drag began.
    private var tileDrag: TileDrag?
    /// The dragged card is drawn this much smaller than the slot it will take, above everything.
    static let draggedCardScale: CGFloat = 0.92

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
        tracker = nil
        originScene = nil
        displayedScene = nil
        solvedDrop = nil
        shownOutcome = nil
        floatingDrop = nil
        lastPointer = nil
        dwellCheck?.cancel()
        dwellCheck = nil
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
        let scene = layout.dropScene(for: entry.workspaceId, dragging: .window(handle))
        originScene = scene
        displayedScene = scene
        tracker = OverviewDropTracker(origin: scene?.shown)
        projection.dragArrangement = OverviewDragArrangement(
            monitorId: monitorId, dragged: handle, frames: [:], draggedFrame: frame,
            workspaceId: entry.workspaceId, slot: scene?.slot
        )
        NSCursor.closedHand.set()
        overview?.dragDidChange()
        updateDrag(on: monitorId, at: startPoint)
        // The card lifts to its dragged size and the slot appears where it was.
        updateWindowDisplays(.structural)
    }

    func updateDrag(on originMonitorId: Monitor.ID, at originPoint: CGPoint) {
        guard case .open = state else {
            cancelDrag()
            return
        }
        guard dragSession != nil else { return }
        let (monitorId, point) = projection.pointerLocation(from: originPoint, on: originMonitorId)
        projection.activeInteractionMonitorId = monitorId
        refresh(on: monitorId, at: point)
    }

    func endDrag(on originMonitorId: Monitor.ID, at originPoint: CGPoint) {
        guard case .open = state else {
            cancelDrag()
            return
        }
        guard let session = dragSession else { return }
        let (monitorId, point) = projection.pointerLocation(from: originPoint, on: originMonitorId)
        projection.activeInteractionMonitorId = monitorId
        let drop = isFloatingOutsideTile(session) ? nil : releaseDrop(on: monitorId, at: point)
        if isFloatingOutsideTile(session) { refresh(on: monitorId, at: point) }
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
        arrangement.slot = nil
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

    /// The drop a release at `point` commits, with its outcome drawn: the target under the pointer if it has been
    /// has completed its dwell, else the one shown (`OverviewDropTracker.release`). Nil when it changes nothing.
    private func releaseDrop(on monitorId: Monitor.ID, at point: CGPoint) -> NiriOverviewDrop? {
        guard let session = dragSession, let dragged, var tracker, let scene = displayedScene,
              let layout = projection.layoutsByMonitor[monitorId]
        else { return nil }
        let pointer = layoutPoint(point, in: layout)
        let placement = tracker.release(pointer: pointer, at: CACurrentMediaTime(), in: scene)
        self.tracker = tracker
        guard let placement,
              let drop = OverviewDropResolver.drop(
                  for: placement, at: pointer, dragging: dragged, in: scene, origin: tracker.origin
              )
        else { return nil }
        // Solved again only when it differs from what is drawn: another target, or a new place inside the tile.
        if drop != solvedDrop {
            // A target that cannot be solved falls back to the one on show; the drop is not lost.
            guard show(drop, on: monitorId, session: session) else { return solvedDrop }
        }
        return drop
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

    private func isFloatingOutsideTile(_ session: OverviewStructuralActions.DragSession) -> Bool {
        guard let entry = windowFacts.visibleManagedEntry(for: session.handle) else { return false }
        return entry.mode == .floating && !entry.isDesktopTileMember
    }

    /// Follows the pointer: feeds it to the tracker, shows the new outcome when the target changed, and moves the
    /// dragged card to the pointer at its dragged size.
    private func refresh(on monitorId: Monitor.ID, at point: CGPoint) {
        guard let session = dragSession, let dragged,
              let layout = projection.layoutsByMonitor[monitorId],
              let entry = windowFacts.visibleManagedEntry(for: session.handle),
              entry.workspaceId == session.workspaceId
        else { return }
        lastPointer = (monitorId, point)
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
        if var tracker, let scene = displayedScene {
            if tracker.update(pointer: pointer, at: CACurrentMediaTime(), in: scene) {
                let drop = tracker.committed.flatMap {
                    OverviewDropResolver.drop(for: $0, at: pointer, dragging: dragged, in: scene, origin: tracker.origin)
                }
                if let drop {
                    if !show(drop, on: monitorId, session: session) {
                        // Could not be solved: back to where it was, and that is the target now.
                        tracker.commit(tracker.origin, at: pointer)
                        showOrigin()
                    }
                } else {
                    showOrigin()
                }
                solved = true
                // Kept in step with what is drawn, should the engine have placed it elsewhere.
                if let shown = displayedScene?.shown, shown != tracker.committed { tracker.commit(shown, at: pointer) }
            }
            self.tracker = tracker
        }
        arrangement = projection.dragArrangement ?? arrangement
        arrangement.draggedFrame = frame(of: draggedSize(fallback: layout), at: pointer, grab: dragged.grab)
        projection.dragArrangement = arrangement
        if solved {
            // Every window springs, from wherever it is drawn now, to its place in the new outcome.
            updateWindowDisplays(.structural)
        } else {
            windowSession.moveDraggedWindow(session.handle, to: arrangement.draggedFrame, on: monitorId)
        }
        scheduleDwellCheck()
    }

    /// The dragged card's size: a little smaller than its slot, or the size it lands at inside the desktop tile.
    private func draggedSize(fallback layout: OverviewLayout) -> CGSize {
        guard let dragged else { return .zero }
        if tracker?.committed == .desktopTile { return dragged.tileSize }
        let slot = displayedScene?.slot?.size ?? layout.window(for: dragged.handle)?.overviewFrame.size ?? .zero
        return CGSize(width: slot.width * Self.draggedCardScale, height: slot.height * Self.draggedCardScale)
    }

    /// Solves `drop`, draws its outcome and makes it the arrangement targets are found in. False when it cannot be
    /// solved.
    private func show(_ drop: NiriOverviewDrop, on monitorId: Monitor.ID, session: OverviewStructuralActions.DragSession)
        -> Bool
    {
        guard let outcome = solveOutcome(drop, token: session.handle.token, in: session.workspaceId),
              let layout = projection.outcomeLayout(on: monitorId, workspaceId: session.workspaceId, outcome: outcome),
              let scene = layout.dropScene(for: session.workspaceId, dragging: .window(session.handle))
        else { return false }
        shownOutcome = outcome
        solvedDrop = drop
        displayedScene = scene
        var arrangement = projection.dragArrangement
            ?? OverviewDragArrangement(monitorId: monitorId, dragged: session.handle, frames: [:], draggedFrame: .zero)
        arrangement.frames = Dictionary(layout.allWindows.map { ($0.handle, $0.overviewFrame) }) { first, _ in first }
        arrangement.tileRegion = layout.niriColumnsByWorkspace[session.workspaceId]?.first(where: \.isDesktopTile)?.frame
        arrangement.workspaceId = session.workspaceId
        arrangement.slot = scene.slot
        projection.dragArrangement = arrangement
        return true
    }

    /// Everything back where it was when the drag began; the slot is the dragged item's own place.
    private func showOrigin() {
        shownOutcome = nil
        solvedDrop = nil
        displayedScene = originScene
        guard var arrangement = projection.dragArrangement else { return }
        arrangement.frames = [:]
        arrangement.tileRegion = nil
        arrangement.slot = originScene?.slot
        projection.dragArrangement = arrangement
    }

    /// Samples the pointer again when a waiting target's dwell is due, so a pointer that stops still adopts it.
    private func scheduleDwellCheck() {
        dwellCheck?.cancel()
        dwellCheck = nil
        guard let deadline = tracker?.nextDeadline else { return }
        let delay = max(0, deadline - CACurrentMediaTime()) + 0.002
        dwellCheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, case .open = state, let last = lastPointer else { return }
            if tileDrag != nil {
                updateTileDrag(at: last.point)
            } else if dragSession != nil {
                refresh(on: last.monitorId, at: last.point)
            }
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
        let scene = layout.dropScene(for: workspaceId, dragging: .desktopTile)
        originScene = scene
        displayedScene = scene
        tracker = OverviewDropTracker(origin: scene?.shown, draggingTile: true)
        projection.dragArrangement = OverviewDragArrangement(
            monitorId: monitorId, dragged: nil, frames: [:], draggedFrame: .zero,
            tileFrame: tile.frame, tileMembers: members, workspaceId: workspaceId, slot: scene?.slot
        )
        NSCursor.closedHand.set()
        overview?.dragDidChange()
        updateTileDrag(at: startPoint)
    }

    func updateTileDrag(at point: CGPoint) {
        guard case .open = state else {
            cancelDrag()
            return
        }
        guard let drag = tileDrag, let layout = projection.layoutsByMonitor[drag.monitorId] else { return }
        lastPointer = (drag.monitorId, point)
        let pointer = layoutPoint(point, in: layout)
        var solved = false
        if var tracker, let scene = displayedScene {
            if tracker.update(pointer: pointer, at: CACurrentMediaTime(), in: scene) {
                let drop = tracker.committed.flatMap {
                    OverviewDropResolver.tileMove(for: $0, in: scene, origin: tracker.origin)
                }
                if let drop {
                    if !showTileMove(drop, drag: drag) {
                        tracker.commit(tracker.origin, at: pointer)
                        showOrigin()
                    }
                } else {
                    showOrigin()
                }
                solved = true
            }
            self.tracker = tracker
        }
        guard var arrangement = projection.dragArrangement else { return }
        let delta = CGPoint(x: pointer.x - drag.start.x, y: pointer.y - drag.start.y)
        arrangement.tileFrame = drag.frame.offsetBy(dx: delta.x, dy: delta.y)
        arrangement.tileMembers = drag.members.mapValues { $0.offsetBy(dx: delta.x, dy: delta.y) }
        projection.dragArrangement = arrangement
        updateWindowDisplays(solved ? .structural : .preserve)
        scheduleDwellCheck()
    }

    /// Solves the tile's move, draws it, and makes it the arrangement targets are found in.
    private func showTileMove(_ drop: NiriOverviewDrop, drag: TileDrag) -> Bool {
        guard let outcome = solveOutcome(drop, token: nil, in: drag.workspaceId),
              let layout = projection.outcomeLayout(on: drag.monitorId, workspaceId: drag.workspaceId, outcome: outcome),
              let scene = layout.dropScene(for: drag.workspaceId, dragging: .desktopTile),
              var arrangement = projection.dragArrangement
        else { return false }
        shownOutcome = outcome
        solvedDrop = drop
        displayedScene = scene
        arrangement.frames = Dictionary(layout.allWindows.map { ($0.handle, $0.overviewFrame) }) { first, _ in first }
        arrangement.slot = scene.slot
        projection.dragArrangement = arrangement
        return true
    }

    func endTileDrag(at point: CGPoint) {
        guard let drag = tileDrag else { return }
        guard let layout = projection.layoutsByMonitor[drag.monitorId] else {
            // Nothing to drop on: the drag ends and everything goes back, rather than staying picked up.
            endSession()
            NSCursor.arrow.set()
            overview?.dragDidChange()
            cancelArrangement()
            return
        }
        updateTileDrag(at: point)
        var drop: NiriOverviewDrop?
        if var tracker, let scene = displayedScene {
            let placement = tracker.release(
                pointer: layoutPoint(point, in: layout), at: CACurrentMediaTime(), in: scene
            )
            drop = placement.flatMap { OverviewDropResolver.tileMove(for: $0, in: scene, origin: tracker.origin) }
            if let move = drop, move != solvedDrop, !showTileMove(move, drag: drag) { drop = solvedDrop }
        }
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
            arrangement.tileRegion = arrangement.slot
            arrangement.slot = nil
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

    private func frame(of size: CGSize, at pointer: CGPoint, grab: CGPoint) -> CGRect {
        CGRect(
            x: pointer.x - size.width * grab.x,
            y: pointer.y - size.height * grab.y,
            width: size.width,
            height: size.height
        )
    }
}
