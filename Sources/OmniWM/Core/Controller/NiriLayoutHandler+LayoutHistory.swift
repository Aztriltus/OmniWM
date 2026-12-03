// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import QuartzCore

struct NiriLayoutChangeStart {
    let workspaceId: WorkspaceDescriptor.ID
    let snapshots: [WorkspaceDescriptor.ID: NiriLayoutSnapshot]
    let startedAt: TimeInterval
    let userActionCount: UInt64
    let sizes: [WindowToken: CGSize]
    let coversEveryNiriWorkspace: Bool
}

extension NiriLayoutHandler {
    func layoutChangeStart(in workspaceId: WorkspaceDescriptor.ID?) -> NiriLayoutChangeStart? {
        layoutChangeStart(in: workspaceId, coveringEveryNiriWorkspace: false)
    }

    func layoutChangeStartCoveringEveryNiriWorkspace(
        in workspaceId: WorkspaceDescriptor.ID?
    ) -> NiriLayoutChangeStart? {
        layoutChangeStart(in: workspaceId, coveringEveryNiriWorkspace: true)
    }

    private func layoutChangeStart(
        in workspaceId: WorkspaceDescriptor.ID?,
        coveringEveryNiriWorkspace: Bool
    ) -> NiriLayoutChangeStart? {
        guard let controller,
              let workspaceId,
              controller.isNiriStrip(workspaceId),
              let engine = controller.niriEngine,
              let main = engine.layoutSnapshot(in: workspaceId, focused: focusedToken(in: workspaceId))
        else { return nil }
        var snapshots = [workspaceId: main]
        var sizes = engine.windowSizes(in: workspaceId)
        if coveringEveryNiriWorkspace {
            captureEveryOtherNiriWorkspace(into: &snapshots, sizes: &sizes, engine: engine, controller: controller)
        }
        return NiriLayoutChangeStart(
            workspaceId: workspaceId,
            snapshots: snapshots,
            startedAt: layoutStepClock(),
            userActionCount: controller.userActionCount,
            sizes: sizes,
            coversEveryNiriWorkspace: coveringEveryNiriWorkspace
        )
    }

    func coveringEveryNiriWorkspace(_ start: NiriLayoutChangeStart?) -> NiriLayoutChangeStart? {
        guard let start, !start.coversEveryNiriWorkspace, let controller, let engine = controller.niriEngine else {
            return start
        }
        var snapshots = start.snapshots
        var sizes = start.sizes
        captureEveryOtherNiriWorkspace(into: &snapshots, sizes: &sizes, engine: engine, controller: controller)
        return NiriLayoutChangeStart(
            workspaceId: start.workspaceId,
            snapshots: snapshots,
            startedAt: start.startedAt,
            userActionCount: start.userActionCount,
            sizes: sizes,
            coversEveryNiriWorkspace: true
        )
    }

    private func captureEveryOtherNiriWorkspace(
        into snapshots: inout [WorkspaceDescriptor.ID: NiriLayoutSnapshot],
        sizes: inout [WindowToken: CGSize],
        engine: NiriLayoutEngine,
        controller: WMController
    ) {
        for other in controller.workspaceManager.workspaces.map(\.id)
            where snapshots.index(forKey: other) == nil && controller.workspaceManager
            .activeLayoutKind(for: other) == .niri
        {
            snapshots[other] = engine.layoutSnapshot(in: other, focused: focusedToken(in: other))
            sizes.merge(engine.windowSizes(in: other)) { here, _ in here }
        }
    }

    func activeLayoutChangeStart() -> NiriLayoutChangeStart? {
        layoutChangeStart(in: controller?.activeWorkspace()?.id)
    }

    func recordLayoutChange(since start: NiriLayoutChangeStart?) {
        guard let start, let engine = controller?.niriEngine else { return }
        engine.recordLayoutChanges(
            in: start.workspaceId,
            since: start.snapshots,
            coveringEveryWorkspace: start.coversEveryNiriWorkspace,
            timing: NiriLayoutStepTiming(
                startedAt: start.startedAt,
                recordedAt: layoutStepClock(),
                sizesAtStart: start.sizes,
                userActionCountAtStart: start.userActionCount
            )
        )
        scheduleOverflowCheck()
    }

    @discardableResult
    func stepLayoutHistory(
        _ direction: NiriLayoutHistoryDirection,
        in requestedWorkspaceId: WorkspaceDescriptor.ID? = nil,
        keepingFocus: Bool = false
    ) -> Bool {
        guard let controller,
              let workspaceId = requestedWorkspaceId ?? layoutHistoryWorkspaceId(),
              controller.isNiriStrip(workspaceId),
              let engine = controller.niriEngine,
              !engine.isLiveColumnMoveActive(in: workspaceId),
              !engine.isLiveStackDropPending(in: workspaceId),
              !isMouseResizeUnderway(engine: engine)
        else { return false }
        if applyLayoutHistoryStep(
            in: workspaceId,
            keepingFocus: keepingFocus,
            frontsRestoredWindow: !keepingFocus,
            step: { engine, wsId, focused in
                engine.stepLayoutHistory(direction, in: wsId, focused: focused)
            }
        ) {
            return true
        }
        return false
    }

    func frontRestoredWindow(
        _ window: NiriWindow,
        in workspaceId: WorkspaceDescriptor.ID,
        controller: WMController
    ) {
        _ = controller.workspaceManager.commitWorkspaceSelection(
            nodeId: window.id,
            focusedToken: window.token,
            in: workspaceId,
            onMonitor: controller.workspaceManager.monitorId(for: workspaceId)
        )
        controller.focusWindow(window.token)
    }

    func isShownOnADisplay(_ workspaceId: WorkspaceDescriptor.ID) -> Bool {
        guard let manager = controller?.workspaceManager, let monitorId = manager.monitorId(for: workspaceId) else {
            return false
        }
        return manager.activeWorkspace(on: monitorId)?.id == workspaceId
    }

    func layoutHistoryWorkspaceId() -> WorkspaceDescriptor.ID? {
        guard let controller else { return nil }
        if let token = controller.focusedManagedTokenForCommand(),
           let workspaceId = controller.workspaceManager.entry(for: token)?.workspaceId,
           controller.workspaceManager.visibleWorkspaceIds().contains(workspaceId)
        {
            return workspaceId
        }
        return controller.activeWorkspace()?.id
    }

    func focusedToken(in workspaceId: WorkspaceDescriptor.ID) -> WindowToken? {
        guard let controller, let engine = controller.niriEngine else { return nil }
        let selected = controller.workspaceManager.niriViewportState(for: workspaceId).selectedNodeId
        return selected.flatMap { engine.findNode(by: $0, in: workspaceId) as? NiriWindow }?.token
    }

    func applyLayoutHistoryStep(
        in workspaceId: WorkspaceDescriptor.ID,
        drawn earlierDrawn: NiriDrawnLayout? = nil,
        focusedBefore: WindowToken? = nil,
        keepingFocus: Bool = false,
        frontsRestoredWindow: Bool = true,
        step: (NiriLayoutEngine, WorkspaceDescriptor.ID, WindowToken?) -> NiriLayoutHistoryStep?
    ) -> Bool {
        guard let controller else { return false }
        var stepped = false
        var fronted: NiriWindow?
        withNiriWorkspaceContext(for: workspaceId) { engine, wsId, motion, state, monitor, workingFrame, gaps, orientation in
            let selected = state.selectedNodeId.flatMap { engine.findNode(by: $0, in: wsId) as? NiriWindow }?.token
            let focused = earlierDrawn == nil ? selected : focusedBefore
            let drawn = earlierDrawn ?? engine.drawnLayout(in: wsId)
            guard let step = step(engine, wsId, focused) else { return }
            let context = NiriInteractionContext(
                workspaceId: wsId,
                motion: motion,
                workingFrame: workingFrame,
                gaps: gaps,
                orientation: orientation
            )
            let kept = keepingFocus ? focused.flatMap { engine.findNode(for: $0, in: wsId) == nil ? nil : $0 } : nil
            if let token = kept ?? step.focused ?? focused, let window = engine.findNode(for: token, in: wsId) {
                if token != focused { fronted = window }
                selectRestoredWindow(window, engine: engine, context: context, state: &state)
            }
            let anchor = state.selectedNodeId.flatMap { engine.findNode(by: $0, in: wsId) as? NiriWindow }
                ?? engine.root(for: wsId)?.allWindows.first
            if let anchor {
                let operation = NiriOperationContext(
                    controller: controller,
                    engine: engine,
                    motion: motion,
                    wsId: wsId,
                    windowNode: anchor,
                    monitor: monitor,
                    orientation: orientation,
                    workingFrame: workingFrame,
                    gaps: gaps
                )
                animateRestoredLayout(from: drawn, operation: operation, context: context, state: state)
            }
            recordLayoutOperation(.columnMoved, in: wsId)
            requestLayoutCommandRelayout(in: wsId)
            startScrollAnimationIfNeeded(for: wsId, state: state, engine: engine)
            stepped = true
        }
        if frontsRestoredWindow, let fronted {
            frontRestoredWindow(fronted, in: workspaceId, controller: controller)
        }
        return stepped
    }

    private func selectRestoredWindow(
        _ window: NiriWindow,
        engine: NiriLayoutEngine,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        state.selectedNodeId = window.id
        let span = engine.findColumn(containing: window, in: context.workspaceId)
            .flatMap { engine.columnScreenSpan($0, context: context, state: state) }
        let shown = span.map {
            $0.lowerBound >= context.workingFrame.minX - 0.5 && $0.upperBound <= context.workingFrame.maxX + 0.5
        } ?? false
        if !shown {
            engine.ensureSelectionVisible(node: window, context: context, state: &state)
        }
    }

    private func animateRestoredLayout(
        from drawn: NiriDrawnLayout,
        operation: NiriOperationContext,
        context: NiriInteractionContext,
        state: ViewportState
    ) {
        let now = operation.engine.animationClock?.now() ?? CACurrentMediaTime()
        operation.engine.stopWindowMoveAnimations(in: operation.wsId)
        let settled = operation.settledFrames(state: state)
        operation.engine.animateRestoredWidths(from: drawn, settled: settled, context: context)
        var drawnView = state
        let manager = operation.controller.workspaceManager
        drawnView.viewOffset = manager.animationDriver.plannedRenderOffset(
            in: operation.wsId,
            localState: state,
            storeOffset: manager.niriViewportState(for: operation.wsId).viewOffset,
            at: now
        )
        operation.engine.animateRestoredWindows(
            from: drawn,
            start: operation.predictedFrames(state: drawnView, at: now),
            context: context
        )
    }
}
