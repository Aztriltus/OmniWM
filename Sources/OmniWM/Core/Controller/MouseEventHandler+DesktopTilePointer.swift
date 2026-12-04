// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

/// The pointer path for windows in the desktop tile, the counterpart of the native title-bar drag for tiled
/// windows: a left press inside the tile is noted; once the pointer drags, the strip's running slide is finished and
/// the tile's windows are left to the user (no frame is written to them); on release each moved or resized window's
/// frame is read once and kept (`WMController.settleDesktopTilePointerDrag`). This is the only way a member's place
/// in the tile changes.
extension MouseEventHandler {
    func beginDesktopTilePress(at location: CGPoint) {
        finishDesktopTilePress()
        guard let controller, let engine = controller.niriEngine,
              let workspaceId = workspaceIdForPointer(at: location) ?? controller.activeWorkspace()?.id,
              let tile = engine.desktopTile(in: workspaceId), !tile.isParked,
              let tileRect = tile.renderedFrame
        else { return }
        let members = tile.windowNodes.filter { controller.workspaceManager.hiddenState(for: $0.token) == nil }
        guard !members.isEmpty else { return }
        // A window wider than the tile at its minimum overhangs it; a press on the overhang is still on the window.
        let pressed = members.contains { $0.renderedFrame?.contains(location) == true }
        // A press on one of the tile's windows takes the selection off the tile itself.
        if pressed { controller.niriLayoutHandler.noteDesktopTileSelection(.windowFocused) }
        guard pressed || tileRect.contains(location) else { return }
        // A press on an edge of the tile's frame resizes the tile (the frame panel runs that drag). Holding the
        // windows here would keep them from following the tile and then store them where they were left.
        if !pressed, let frame = DesktopTileFrameGeometry.frameRect(tile: tileRect),
           DesktopTileFrameGeometry.hitZone(at: location, frame: frame).edge != nil
        {
            return
        }
        state.desktopTilePress = DesktopTilePress(workspaceId: workspaceId, tokens: members.map(\.token))
    }

    func holdDesktopTilePressIfNeeded() {
        guard var press = state.desktopTilePress, !press.isHeld, let controller else { return }
        finishNiriSlideBeforeDrag(in: press.workspaceId, controller: controller)
        press.isHeld = true
        state.desktopTilePress = press
        controller.axManager.holdFramesForPointer(press.tokens)
    }

    func finishDesktopTilePress() {
        guard let press = state.desktopTilePress else { return }
        state.desktopTilePress = nil
        guard press.isHeld, let controller else { return }
        controller.axManager.releasePointerHold()
        controller.settleDesktopTilePointerDrag(in: press.workspaceId, tokens: press.tokens)
    }

    func holdsDesktopTileWindow(_ token: WindowToken) -> Bool {
        state.desktopTilePress?.isHeld == true && state.desktopTilePress?.tokens.contains(token) == true
    }
}
