// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

@MainActor
final class OverviewDragAutoScroll: NSObject {
    private var link: CADisplayLink?
    private(set) var monitorId: Monitor.ID?
    var pointer: CGPoint = .zero
    var velocity: CGFloat = 0
    var horizontalVelocity: CGFloat = 0
    var stripWorkspaceId: WorkspaceDescriptor.ID?
    var onTick: ((Monitor.ID, CGFloat) -> Void)?
    var onStripTick: ((Monitor.ID, WorkspaceDescriptor.ID, CGFloat) -> Void)?

    func update(
        monitorId: Monitor.ID,
        pointer: CGPoint,
        velocity: CGFloat,
        horizontalVelocity: CGFloat = 0,
        stripWorkspaceId: WorkspaceDescriptor.ID? = nil
    ) {
        self.pointer = pointer
        guard velocity != 0 || horizontalVelocity != 0 else {
            stop()
            return
        }
        if self.monitorId != monitorId || link == nil {
            stop()
            guard let screen = NSScreen.screens.first(where: { $0.displayId == monitorId.displayId }) else { return }
            let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
            self.monitorId = monitorId
        }
        self.velocity = velocity
        self.horizontalVelocity = horizontalVelocity
        self.stripWorkspaceId = stripWorkspaceId
    }

    func stop() {
        link?.invalidate()
        link = nil
        monitorId = nil
        velocity = 0
        horizontalVelocity = 0
        stripWorkspaceId = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        advance(by: link.targetTimestamp - link.timestamp)
    }

    func advance(by duration: CFTimeInterval) {
        guard let monitorId, velocity != 0 || horizontalVelocity != 0 else { return }
        if velocity != 0 {
            onTick?(monitorId, velocity * CGFloat(duration))
        }
        if let stripWorkspaceId, horizontalVelocity != 0 {
            onStripTick?(monitorId, stripWorkspaceId, horizontalVelocity * CGFloat(duration))
        }
    }
}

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
    let autoScroll = OverviewDragAutoScroll()

    private var state: OverviewState {
        overview?.state ?? .closed
    }

    private var windowFacts: OverviewWindowFacts {
        structuralActions.windowFacts
    }

    var isActive: Bool {
        dragSession != nil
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
        autoScroll.onTick = { [weak self] monitorId, delta in
            self?.autoScrollStep(on: monitorId, by: delta)
        }
        autoScroll.onStripTick = { [weak self] monitorId, workspaceId, delta in
            self?.autoScrollStripStep(on: monitorId, workspaceId: workspaceId, by: delta)
        }
    }

    func reset() {
        autoScroll.stop()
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
    }

    private func autoScrollStep(on monitorId: Monitor.ID, by delta: CGFloat) {
        guard dragSession != nil, case .open = state,
              let before = projection.layoutsByMonitor[monitorId]?.scrollOffset
        else {
            autoScroll.stop()
            return
        }
        projection.adjustScrollOffset(by: delta, on: monitorId)
        guard projection.layoutsByMonitor[monitorId]?.scrollOffset != before else {
            autoScroll.velocity = 0
            if autoScroll.horizontalVelocity == 0 {
                autoScroll.stop()
            }
            return
        }
        refresh(on: monitorId, at: autoScroll.pointer, resolvingAgain: true)
    }

    private func autoScrollStripStep(
        on monitorId: Monitor.ID,
        workspaceId: WorkspaceDescriptor.ID,
        by delta: CGFloat
    ) {
        guard dragSession != nil, case .open = state else {
            autoScroll.stop()
            return
        }
        let panned = projection.panStrip(workspaceId, by: -delta, on: monitorId)
        guard panned else {
            autoScroll.horizontalVelocity = 0
            if autoScroll.velocity == 0 {
                autoScroll.stop()
            }
            return
        }
        let stripScroll = stripAutoScrollParameters(at: autoScroll.pointer, on: monitorId)
        autoScroll.horizontalVelocity = stripScroll.velocity
        autoScroll.stripWorkspaceId = stripScroll.workspaceId
        // The strip moved under the pointer: the outcome moves with it.
        refresh(on: monitorId, at: autoScroll.pointer, resolvingAgain: true, outcomeMoved: true)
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
        projection.dragArrangement = OverviewDragArrangement(
            monitorId: monitorId, dragged: handle, frames: [:], draggedFrame: frame
        )
        NSCursor.closedHand.set()
        overview?.dragDidChange()
        updateDrag(on: monitorId, at: startPoint)
    }

    private func stripAutoScrollParameters(
        at point: CGPoint,
        on monitorId: Monitor.ID
    ) -> (velocity: CGFloat, workspaceId: WorkspaceDescriptor.ID?) {
        guard let layout = projection.layoutsByMonitor[monitorId],
              let stripSection = layout.workspaceSection(at: point),
              !stripSection.ribbonFrame.isEmpty
        else { return (0, nil) }
        let velocity = OverviewLayoutCalculator.dragStripAutoScrollVelocity(
            pointer: CGPoint(x: point.x, y: point.y + layout.scrollOffset),
            stripFrame: stripSection.ribbonFrame,
            orientation: stripSection.orientation
        )
        return (velocity, stripSection.workspaceId)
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
        let stripScroll = stripAutoScrollParameters(at: point, on: monitorId)
        autoScroll.update(
            monitorId: monitorId,
            pointer: point,
            velocity: OverviewLayoutCalculator.dragAutoScrollVelocity(
                pointerY: point.y,
                viewportFrame: projection.viewportFrame(for: monitorId),
                scale: projection.layoutsByMonitor[monitorId]?.scale ?? 1
            ),
            horizontalVelocity: stripScroll.velocity,
            stripWorkspaceId: stripScroll.workspaceId
        )
    }

    func endDrag(on originMonitorId: Monitor.ID, at originPoint: CGPoint) {
        guard case .open = state else {
            cancelDrag()
            return
        }
        guard let session = dragSession else { return }
        autoScroll.stop()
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
        autoScroll.stop()
        let wasActive = dragSession != nil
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
        outcomeMoved: Bool = false,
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
            let drop = layout.dropScene(for: session.workspaceId)
                .flatMap { OverviewDropResolver.resolve(at: pointer, dragging: dragged, in: $0) }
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
        if solved || outcomeMoved {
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
        if solved || outcomeMoved {
            // Every window springs, from wherever it is drawn now, to its place in the new outcome.
            updateWindowDisplays(outcomeMoved && !solved ? .immediate : .structural)
        } else {
            windowSession.moveDraggedWindow(session.handle, to: arrangement.draggedFrame, on: monitorId)
        }
    }

    private func solveOutcome(
        _ drop: NiriOverviewDrop,
        token: WindowToken,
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
