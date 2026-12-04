// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension NiriLayoutHandler {
    func overviewSnapshot(
        for workspaceId: WorkspaceDescriptor.ID,
        viewportState: ViewportState? = nil
    ) -> NiriOverviewWorkspaceSnapshot? {
        guard let controller,
              let engine = controller.niriEngine,
              !engine.columns(in: workspaceId).isEmpty,
              let monitor = controller.workspaceManager.monitor(for: workspaceId),
              let snapshot = makeWorkspaceSnapshot(
                  workspaceId: workspaceId,
                  monitor: monitor,
                  options: SnapshotOptions(
                      viewportState: viewportState ?? controller.workspaceManager.niriViewportState(for: workspaceId),
                      useScrollAnimationPath: false,
                      removalSeed: nil,
                      isActiveWorkspace: controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id)?.id
                          == workspaceId
                  )
              )
        else { return nil }
        let area = WorkingAreaContext(
            workingFrame: snapshot.niriWorkingFrame,
            singleWindowFrame: snapshot.monitor.workingFrame,
            fullscreenLayoutFrame: snapshot.fullscreenLayoutFrame,
            viewFrame: snapshot.monitor.frame,
            scale: snapshot.monitor.scale
        )
        return controller.workspaceManager.withEngineMutationScope(in: workspaceId, label: "overview_geometry") {
            engine.overviewSnapshot(
                for: workspaceId,
                state: snapshot.viewportState,
                geometry: NiriLayoutGeometry(
                    workingArea: area,
                    gaps: LayoutGaps(horizontal: snapshot.gap, vertical: snapshot.gap),
                    orientation: snapshot.monitor.orientation
                )
            )
        }
    }

    /// The strip as it would be after `drop` (`token` nil when the desktop tile itself is dragged), solved by the engine and then undone. Nothing is written: no window,
    /// no viewport, no history.
    func overviewDropOutcome(
        _ drop: NiriOverviewDrop,
        token: WindowToken?,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> NiriOverviewWorkspaceSnapshot? {
        guard let controller, let engine = controller.niriEngine,
              let context = overviewDropContext(in: workspaceId, engine: engine)
        else { return nil }
        var state = controller.workspaceManager.niriViewportState(for: workspaceId)
        return controller.workspaceManager.withEngineMutationScope(in: workspaceId, label: "overview_outcome") {
            engine.withHypothesis(in: workspaceId) {
                guard engine.performOverviewDrop(drop, token: token, context: context, state: &state) else {
                    return nil
                }
                return overviewSnapshot(for: workspaceId, viewportState: state)
            }
        }
    }

    /// Commits `drop` with the same engine operation the outcome preview used.
    @discardableResult
    func commitOverviewDrop(
        _ drop: NiriOverviewDrop,
        token: WindowToken?,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> Bool {
        guard let controller, let engine = controller.niriEngine,
              let context = overviewDropContext(in: workspaceId, engine: engine)
        else { return false }
        var committed = false
        controller.workspaceManager.withEngineMutationScope(in: workspaceId, label: "overview_drop", source: .mouse) {
            controller.workspaceManager.withNiriViewportState(for: workspaceId) { state in
                committed = engine.performOverviewDrop(drop, token: token, context: context, state: &state)
            }
        }
        if committed {
            recordLayoutOperation(token.map { .windowInserted(token: $0) } ?? .columnMoved, in: workspaceId, source: .mouse)
        }
        return committed
    }

    /// Steps the desktop tile through the screen's widths. Overview is where an empty tile can be picked, so this
    /// does not go through a focused window. One undo step.
    func stepDesktopTileWidth(wider: Bool, in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        guard let controller, let engine = controller.niriEngine,
              let tile = engine.desktopTile(in: workspaceId),
              let context = overviewDropContext(in: workspaceId, engine: engine)
        else { return false }
        var stepped = false
        controller.workspaceManager.withEngineMutationScope(in: workspaceId, label: "desktop_tile_width") {
            controller.workspaceManager.withNiriViewportState(for: workspaceId) { state in
                stepped = engine.stepDesktopTileWidthAsUndoStep(
                    tile, wider: wider, focused: focusedToken(in: workspaceId), context: context, state: &state
                )
            }
        }
        if stepped {
            recordLayoutOperation(.containerPrimarySpanChanged, in: workspaceId)
        }
        return stepped
    }

    private func overviewDropContext(
        in workspaceId: WorkspaceDescriptor.ID,
        engine: NiriLayoutEngine
    ) -> NiriInteractionContext? {
        guard let controller, let monitor = controller.workspaceManager.monitor(for: workspaceId) else { return nil }
        return NiriInteractionContext(
            workspaceId: workspaceId,
            motion: .disabled,
            workingFrame: controller.niriWorkingFrame(for: monitor),
            gaps: controller.innerGap(for: monitor),
            orientation: resolvedOrientation(for: workspaceId, monitor: monitor, engine: engine)
        )
    }
}
