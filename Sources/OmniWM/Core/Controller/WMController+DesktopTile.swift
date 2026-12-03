// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension WMController {
    private static let desktopTileReleasePollInterval: Duration = .milliseconds(50)
    /// How long a release that lands during a gesture or scroll animation waits for it to end before giving up.
    private static let desktopTileBusyWaitLimit: Duration = .seconds(2)

    /// The user moved or resized a floating window in the desktop tile. While the mouse button is held the move is
    /// still going on; the window's new frame is adopted, pulled back inside the tile, once the button is released.
    func adoptDesktopTileFrame(of token: WindowToken, observedFrame: CGRect, requeueWhileBusy: Bool = true) {
        if isLeftMouseButtonPressed {
            awaitDesktopTileRelease(of: token)
            return
        }
        guard let entry = workspaceManager.entry(for: token), entry.isDesktopTileMember,
              workspaceManager.hiddenState(for: token) == nil
        else { return }
        if isDesktopTileAdoptionBusy(in: entry.workspaceId) {
            if requeueWhileBusy { awaitDesktopTileRelease(of: token) }
            return
        }
        guard let engine = niriEngine else { return }
        let workspaceId = entry.workspaceId
        let adopted = workspaceManager.withEngineMutationScope(in: workspaceId, label: "desktop_tile_adopt") {
            engine.adoptDesktopTileFrame(observedFrame, for: token, in: workspaceId)
        }
        guard let adopted else { return }
        workspaceManager.updateFloatingGeometry(
            frame: adopted,
            for: token,
            referenceMonitor: workspaceManager.monitor(for: workspaceId),
            restoreToFloating: true
        )
        // The window may have been dropped where the strip last put it; the clamped frame must still be written.
        axManager.forceApplyNextFrame(for: entry.windowId)
        layoutRefreshController.requestRelayout(reason: .axWindowChanged, affectedWorkspaceIds: [workspaceId])
    }

    private var isLeftMouseButtonPressed: Bool {
        mouseEventHandler.pressedMouseButtonsProvider() & MouseEventHandler.MouseButton.left.pressedMask != 0
    }

    private func awaitDesktopTileRelease(of token: WindowToken) {
        guard desktopTileAdoptionsAwaitingRelease.insert(token).inserted else { return }
        pollDesktopTileRelease(of: token)
    }

    private func isDesktopTileAdoptionBusy(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        isInteractiveGestureActive || niriLayoutHandler.hasScrollAnimation(for: workspaceId)
    }

    private func pollDesktopTileRelease(of token: WindowToken) {
        Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: Self.desktopTileReleasePollInterval)
                guard let self else { return }
                guard self.isLeftMouseButtonPressed else { break }
            }
            // The release can land while the strip is still animating or a gesture is still going; wait that out,
            // bounded, and adopt once it has ended.
            let deadline = ContinuousClock.now.advanced(by: Self.desktopTileBusyWaitLimit)
            while let self,
                  let entry = self.workspaceManager.entry(for: token),
                  self.isDesktopTileAdoptionBusy(in: entry.workspaceId),
                  ContinuousClock.now < deadline
            {
                try? await Task.sleep(for: Self.desktopTileReleasePollInterval)
            }
            guard let self else { return }
            self.desktopTileAdoptionsAwaitingRelease.remove(token)
            guard let entry = self.workspaceManager.entry(for: token),
                  let frame = self.liveFrame(for: entry)
            else { return }
            self.adoptDesktopTileFrame(of: token, observedFrame: frame, requeueWhileBusy: false)
        }
    }
}
