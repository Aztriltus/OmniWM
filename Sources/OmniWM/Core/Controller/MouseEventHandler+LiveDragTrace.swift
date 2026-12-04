// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension MouseEventHandler {
    func traceLiveDrag(_ label: String, at location: CGPoint) {
        guard MouseTrace.shared.isActive, let move = controller?.niriEngine?.liveColumnMove else { return }
        traceLiveStrip(label, in: move.workspaceId, at: location)
    }

    func traceLiveStrip(_ label: String, in workspaceId: WorkspaceDescriptor.ID, at location: CGPoint?) {
        guard MouseTrace.shared.isActive,
              let controller,
              let engine = controller.niriEngine
        else { return }
        let viewport = controller.workspaceManager.niriViewportState(for: workspaceId)
        let strip = liveColumnContext(for: workspaceId).map {
            engine.liveColumnStrip(context: $0, state: viewport)
        } ?? []
        traceLiveStrip(label, in: workspaceId, at: location, strip: strip, viewport: viewport)
    }

    func traceLiveStrip(
        _ label: String,
        in workspaceId: WorkspaceDescriptor.ID,
        at location: CGPoint?,
        strip: [LiveColumnMove.StripColumn],
        viewport: ViewportState
    ) {
        guard MouseTrace.shared.isActive,
              let controller,
              let engine = controller.niriEngine
        else { return }
        let move = engine.liveColumnMove
        let live = controller.workspaceManager.animationDriver.liveViewOffset(
            in: workspaceId,
            semanticOffset: viewport.viewOffset
        )
        let trace = LiveStripTrace(
            label: label,
            workspaceId: workspaceId,
            activeColumnIndex: viewport.activeColumnIndex,
            viewOffset: String(format: "%.0f", viewport.viewOffset),
            liveOffset: live.map { String(format: "%.0f", $0) },
            lock: move?.lockedTarget.map { lock in
                .init(
                    windowIds: engine.liveColumn(withId: lock.columnId, in: workspaceId)?.windowNodes
                        .map(\.token.windowId),
                    side: lock.side
                )
            },
            columns: strip.map { placed in
                .init(
                    windowIds: placed.column.windowNodes.map(\.token.windowId),
                    isHomeSpot: placed.column.isLiveHomeSpot,
                    isDropSpace: placed.column.isLiveDropSpace,
                    minX: Int(placed.minX),
                    maxX: Int(placed.maxX)
                )
            },
            phase: move?.phase
        )
        guard !label.hasPrefix("update") || trace != liveDragSession?.tracedView else { return }
        liveDragSession?.tracedView = trace
        MouseTrace.record("live-drag \(label) at=\(TraceFormat.point(location)) \(trace.view)")
    }
}
