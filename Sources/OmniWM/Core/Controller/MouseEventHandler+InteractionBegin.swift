// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    func beginNiriResize(
        window tiledWindow: NiriWindow,
        engine: NiriLayoutEngine,
        wsId: WorkspaceDescriptor.ID,
        at location: CGPoint,
        source: MouseInputState.InteractionSource
    ) -> Bool {
        guard let controller,
              let monitor = controller.workspaceManager.monitor(for: wsId),
              let frame = tiledWindow.renderedFrame ?? tiledWindow.frame,
              engine.interactiveResizeTarget(windowId: tiledWindow.id, in: wsId) != nil
        else { return false }

        let edges = resizeEdges(for: location, in: frame)
        let orientation = resolvedNiriOrientation(
            engine: engine,
            workspaceId: wsId,
            monitor: monitor
        )
        controller.niriLayoutHandler.cancelActiveAnimations(for: wsId)
        let currentViewOffset = controller.workspaceManager.niriViewportState(for: wsId).viewOffset
        guard engine.interactiveResizeBegin(
            windowId: tiledWindow.id,
            edges: edges,
            startLocation: location,
            in: wsId,
            orientation: orientation,
            viewOffset: currentViewOffset
        ) else { return false }

        state.isResizing = true
        state.activeInteractionSource = source
        tapInputs.capturedInteractionButton = source.mouseButton
        state.currentHoveredEdges = edges
        edges.cursor.set()

        return true
    }
}
