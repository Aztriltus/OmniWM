// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension NiriLayoutHandler {
    @discardableResult
    func moveWindow(direction: Direction) -> WindowMoveOutcome {
        guard let handle = selectedWindowHandleInActiveWorkspace() else { return .blocked }
        let outcome = moveWindow(handle: handle, direction: direction)
        return commitWindowMoveOutcome(outcome, handle: handle, direction: direction)
    }

    private func commitWindowMoveOutcome(
        _ outcome: StructuralMutationOutcome,
        handle: WindowHandle,
        direction: Direction
    ) -> WindowMoveOutcome {
        commitNormalStructuralMutation(outcome)
        let moveOutcome: WindowMoveOutcome = switch outcome {
        case .changed:
            .movedWithinWorkspace
        case .atWorkspaceEdge:
            .atWorkspaceEdge
        case .unchanged:
            .blocked
        }
        NiriLayoutTrace.record(
            .move,
            workspaceId: controller?.workspaceManager.entry(for: handle.id)?.workspaceId,
            "\(direction) win=\(handle.id.windowId) outcome=\(moveOutcome)"
        )
        return moveOutcome
    }

    func moveWindow(handle: WindowHandle, direction: Direction) -> StructuralMutationOutcome {
        var edgeOutcome = WindowMoveOutcome.blocked
        let outcome = performStructuralMutation(handle: handle) { ctx, state in
            edgeOutcome = windowMoveOutcomeAtEdge(
                for: ctx.windowNode,
                direction: direction,
                engine: ctx.engine,
                in: ctx.wsId,
                orientation: ctx.orientation
            )
            return performWindowMove(in: ctx, direction: direction, state: &state)
        }

        if case .unchanged = outcome, edgeOutcome == .atWorkspaceEdge {
            return .atWorkspaceEdge
        }
        return outcome
    }

    private func performWindowMove(
        in ctx: NiriOperationContext,
        direction: Direction,
        state: inout ViewportState
    ) -> NiriStructuralMutation? {
        let oldFrames = ctx.engine.captureWindowFrames(in: ctx.wsId)
        let context = ctx.interactionContext(motion: ctx.motion)
        let move = switch direction {
        case .left,
             .right:
            ctx.engine.shortcutMoveSideways(ctx.windowNode, direction: direction, context: context, state: &state)
        case .up,
             .down:
            ctx.engine.shortcutMoveVertically(ctx.windowNode, direction: direction, context: context, state: &state)
        }
        switch move {
        case nil:
            return nil
        case .columnMoved:
            return NiriStructuralMutation(operation: .columnMoved)
        case .windowMovedInColumn:
            return NiriStructuralMutation(
                operation: .windowMovedInColumn(token: ctx.windowNode.token),
                stackSwap: (oldFrames, nil)
            )
        case .windowExpelled,
             .windowJoinedColumn:
            ctx.preparePredictedSizeAnimation(state: state, oldFrames: oldFrames)
            return NiriStructuralMutation(operation: .windowConsumedOrExpelled(token: ctx.windowNode.token))
        }
    }

    @discardableResult
    func moveWindowWithinContainer(direction: Direction) -> WindowMoveOutcome {
        guard let handle = selectedWindowHandleInActiveWorkspace() else { return .blocked }
        return commitWindowMoveOutcome(
            moveWindowWithinContainer(handle: handle, direction: direction),
            handle: handle,
            direction: direction
        )
    }

    func moveWindowWithinContainer(
        handle: WindowHandle,
        direction: Direction
    ) -> StructuralMutationOutcome {
        guard let step = direction.secondaryStep(for: .horizontal) else { return .unchanged }
        var edgeOutcome = WindowMoveOutcome.blocked
        let outcome = performStructuralMutation(handle: handle) { ctx, _ in
            edgeOutcome = windowMoveOutcomeAtEdge(
                for: ctx.windowNode,
                direction: direction,
                engine: ctx.engine,
                in: ctx.wsId,
                orientation: .horizontal
            )
            let oldFrames = ctx.engine.captureWindowFrames(in: ctx.wsId)
            guard ctx.engine.moveWindowWithinContainer(
                ctx.windowNode,
                step: step,
                in: ctx.wsId
            ) else {
                return nil
            }
            return NiriStructuralMutation(
                operation: .windowMovedInColumn(token: ctx.windowNode.token),
                stackSwap: (oldFrames, nil)
            )
        }

        if case .unchanged = outcome, edgeOutcome == .atWorkspaceEdge {
            return .atWorkspaceEdge
        }
        return outcome
    }

}
