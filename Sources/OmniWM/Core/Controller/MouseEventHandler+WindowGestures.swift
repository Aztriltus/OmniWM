// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    func supportsColumnScroll(in controller: WMController) -> Bool {
        controller.niriEngine != nil
    }

    func gestureColumnScrollAxis(
        workspaceId: WorkspaceDescriptor.ID,
        monitor: Monitor,
        supportsColumnScroll: Bool
    ) -> GestureAxis {
        guard let engine = controller?.niriEngine, supportsColumnScroll else { return .horizontal }
        return resolvedNiriOrientation(engine: engine, workspaceId: workspaceId, monitor: monitor) == .horizontal
            ? .horizontal
            : .vertical
    }

    func windowGestureTarget(
        at location: CGPoint,
        wsId: WorkspaceDescriptor.ID
    ) -> WindowToken? {
        controller?.niriEngine?.hitTestTiled(point: location, in: wsId)?.token
    }

    func beginGestureWindowInteraction(
        _ mode: TrackpadGestureMode,
        lockedContext: MouseInputState.LockedGestureContext
    ) -> Bool {
        guard let controller,
              let token = lockedContext.windowGestureTarget,
              controller.workspaceManager.descriptor(for: lockedContext.workspaceId) != nil
        else { return false }
        let wsId = lockedContext.workspaceId
        let location = lockedContext.startLocation
        let began: Bool
        switch mode {
        case .windowMove:
            guard let engine = controller.niriEngine, let window = engine.findNode(for: token, in: wsId) else {
                return false
            }
            began = beginNiriGestureMove(window: window, engine: engine, wsId: wsId, at: location)
        case .windowResize:
            guard let engine = controller.niriEngine, let window = engine.findNode(for: token, in: wsId) else {
                return false
            }
            began = beginNiriResize(window: window, engine: engine, wsId: wsId, at: location, source: .trackpadGesture)
        case .overview,
             .columnScroll:
            return false
        }
        guard began else {
            MouseTrace.record("gesture: \(mode) begin refused for \(token) at \(TraceFormat.point(location))")
            return false
        }
        MouseTrace.record(
            "gesture: \(mode) began on \(token) at \(TraceFormat.point(location))"
                + (mode == .windowResize ? " edges=\(state.currentHoveredEdges)" : "")
        )
        return true
    }

    /// Trackpad window move and resize gestures are off (`TrackpadGestureIntent.Config`); these
    /// speeds only matter if they are turned back on.
    static let windowMoveGestureSpeed = 2.0
    static let windowResizeGestureSpeed = 1.0

    func gestureWindowLocation(for lockedContext: MouseInputState.LockedGestureContext) -> CGPoint {
        guard let controller, let monitor = controller.workspaceManager.monitor(byId: lockedContext.monitorId) else {
            return lockedContext.startLocation
        }
        let isMove = state.activeGestureMode == .windowMove
        return gestureWindowLocation(
            for: lockedContext,
            in: monitor.frame,
            speed: isMove ? Self.windowMoveGestureSpeed : Self.windowResizeGestureSpeed,
            clamp: isMove
        )
    }

    func gestureWindowLocation(
        for lockedContext: MouseInputState.LockedGestureContext,
        in monitorFrame: CGRect,
        speed: Double,
        clamp: Bool
    ) -> CGPoint {
        TrackpadGestureIntent.windowGestureLocation(
            start: lockedContext.startLocation,
            startTouch: CGPoint(x: state.gestureStartX, y: state.gestureStartY),
            currentTouch: CGPoint(x: state.gestureLastAverageX, y: state.gestureLastAverageY),
            monitorFrame: monitorFrame,
            sensitivity: CGFloat(speed),
            clampToMonitor: clamp
        )
    }

    func commitGestureWindowInteraction(lockedContext: MouseInputState.LockedGestureContext) {
        guard state.gestureOwnsWindowInteraction else { return }
        let location = gestureWindowLocation(for: lockedContext)
        MouseTrace.record(
            "gesture: \(state.activeGestureMode.map { "\($0)" } ?? "") completed at \(TraceFormat.point(location))"
        )
        if state.isMoving {
            completeActiveMove(at: location)
        } else if state.isResizing {
            completeActiveResize()
        }
    }

    func cancelGestureWindowInteraction() {
        guard state.gestureOwnsWindowInteraction else { return }
        MouseTrace.record("gesture: \(state.activeGestureMode.map { "\($0)" } ?? "") cancelled")
        cancelActiveMouseInteraction()
    }
}
