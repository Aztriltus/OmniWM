// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

/// A floating window in the desktop tile is as dumb as a tiled window: the layout derives its frame from the tile's
/// rectangle and its stored relative frame, in the same pass and through the same writes and parking as the tiled
/// windows. Its relative frame changes only when the user drags or resizes it with the pointer (settled on release,
/// `MouseEventHandler+DesktopTilePointer`), or when the app resizes its own window.
extension WMController {
    /// Whether anything is moving the strip, so frames observed now are frames this app is still writing.
    func isDesktopTileStripMoving(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        if isInteractiveGestureActive || niriLayoutHandler.hasScrollAnimation(for: workspaceId) { return true }
        if workspaceManager.animationDriver.hasMotion(in: workspaceId) { return true }
        return niriEngine?.hasAnyColumnAnimationsRunning(in: workspaceId) == true
    }

    /// Accessibility reported a new frame for a window in the desktop tile. It never moves the window's place: an
    /// echo of our own write is ignored, a size the app chose is kept with the window's top-left corner fixed, and
    /// any other move is undone by writing the derived frame again.
    func handleDesktopTileMemberFrameChange(_ entry: WindowState, observedFrame: CGRect) {
        let workspaceId = entry.workspaceId
        guard workspaceManager.hiddenState(for: entry.token) == nil,
              let engine = niriEngine,
              let relative = engine.desktopTileRelativeFrame(of: entry.token, in: workspaceId)
        else { return }
        let decision = DesktopTileMemberObservation.decide(
            observed: observedFrame,
            storedSize: relative.size,
            disposition: axManager.frameObservationDisposition(for: entry.windowId, observedFrame: observedFrame),
            isPointerHeld: mouseEventHandler.holdsDesktopTileWindow(entry.token),
            isStripMoving: isDesktopTileStripMoving(in: workspaceId)
        )
        switch decision {
        case .ignore:
            return
        case .reassert:
            // A window that refuses the frame it is given (fixed size, or a position it clamps) is not written the
            // same frame again for every move it makes itself: invalidating would clear the refusal the ledger
            // reached and start the writes over, for ever.
            guard !axManager.hasTerminalRefusal(for: entry.windowId) else { return }
        case let .resize(size):
            workspaceManager.withEngineMutationScope(in: workspaceId, label: "desktop_tile_app_resize") {
                _ = engine.resizeDesktopTileMember(entry.token, to: size, in: workspaceId)
            }
        }
        // As for a tiled window moved from outside: forget the frame we last wrote, so the relayout writes the
        // derived one again, under the ledger's usual retry budget and refusal handling.
        axManager.invalidateAppliedFrame(for: entry.windowId)
        layoutRefreshController.requestRelayout(reason: .axWindowChanged, affectedWorkspaceIds: [workspaceId])
    }

    /// The pointer that dragged inside the desktop tile was released: each window the drag moved or resized keeps
    /// the frame it was left at, read once now and measured against the tile as drawn now, pulled back inside.
    func settleDesktopTilePointerDrag(in workspaceId: WorkspaceDescriptor.ID, tokens: [WindowToken]) {
        guard let engine = niriEngine else { return }
        for token in tokens {
            guard let entry = workspaceManager.entry(for: token), entry.isDesktopTileMember,
                  entry.workspaceId == workspaceId,
                  workspaceManager.hiddenState(for: token) == nil,
                  let observed = mouseEventHandler.terminalNativeWindowFrame(for: entry),
                  let relative = engine.desktopTileRelativeFrame(of: token, in: workspaceId),
                  let tileRect = engine.desktopTile(in: workspaceId)?.renderedFrame,
                  !observed.approximatelyEqual(
                      to: DesktopTileGeometry.absolute(relative, in: tileRect),
                      tolerance: FrameTolerance.frameWrite
                  )
            else { continue }
            let settled = workspaceManager.withEngineMutationScope(in: workspaceId, label: "desktop_tile_pointer") {
                engine.settleDesktopTilePointerMove(observed, for: token, in: workspaceId)
            }
            guard let settled else { continue }
            workspaceManager.updateFloatingGeometry(
                frame: settled,
                for: token,
                referenceMonitor: workspaceManager.monitor(for: workspaceId),
                restoreToFloating: true
            )
            axManager.forceApplyNextFrame(for: entry.windowId)
        }
        layoutRefreshController.requestRelayout(reason: .axWindowChanged, affectedWorkspaceIds: [workspaceId])
    }
}
