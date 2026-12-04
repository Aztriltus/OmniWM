// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension NiriLayoutHandler {
    func syncWindowsAndInstallConstraints(
        pass: NiriLayoutPass,
        selectedNodeId: NodeId?,
        preferredFocusToken: WindowToken?
    ) {
        let containerSizingStates = containerSizingStatesForMissingWindows(pass: pass)
        let desktopTileMembers = pass.windows.reduce(into: [WindowToken: CGRect]()) { members, window in
            members[window.token] = window.desktopTileArrivalFrame
        }
        _ = pass.engine.syncWindows(
            pass.windowTokens,
            in: pass.wsId,
            selectedNodeId: selectedNodeId,
            focusedToken: preferredFocusToken,
            containerSizingStates: containerSizingStates,
            unpositionedPlacements: unpositionedPlacements(pass: pass),
            desktopTileMembers: desktopTileMembers
        )
        for window in pass.windows {
            pass.engine.updateWindowConstraints(
                for: window.token,
                constraints: window.constraints,
                packingHints: window.desktopTileArrivalFrame == nil ? window.packingHints : .none,
                in: pass.wsId,
                motion: controller?.motionPolicy.snapshot() ?? .enabled
            )
        }
        pass.engine.fitDesktopTileWidth(in: pass.wsId, workingSpan: pass.insetFrame.width, gap: pass.gap)
    }

    private func containerSizingStatesForMissingWindows(
        pass: NiriLayoutPass
    ) -> [WindowToken: NiriContainerSizingState]? {
        guard let controller else { return nil }

        var states: [WindowToken: NiriContainerSizingState]?
        for token in pass.windowTokens where pass.engine.findNode(for: token, in: pass.wsId) == nil {
            guard let state = sizingStateForMissingWindow(token, pass: pass, controller: controller)
            else { continue }
            if states == nil {
                states = [:]
            }
            states?[token] = state
        }
        return states
    }

    private func sizingStateForMissingWindow(
        _ token: WindowToken, pass: NiriLayoutPass, controller: WMController
    ) -> NiriContainerSizingState? {
        if let detached = controller.workspaceManager.restoreIntent(for: token)?.detachedNiriContainerSizingState {
            return detached
        }
        if let initial = controller.workspaceManager.admissionHints(for: token)?.initialNiriContainerPrimarySpan {
            return pass.engine.initialContainerSizingState(for: CGFloat(initial))
        }
        return nil
    }

    private func unpositionedPlacements(
        pass: NiriLayoutPass
    ) -> [WindowToken: PersistedNiriPlacement]? {
        guard let controller else { return nil }

        var placements: [WindowToken: PersistedNiriPlacement]?
        for token in pass.windowTokens where pass.engine.findNode(for: token, in: pass.wsId) == nil {
            guard let placement = controller.workspaceManager.restoreIntent(for: token)?.niriPlacement,
                  !placement.hasColumnPosition
            else { continue }
            if placements == nil {
                placements = [:]
            }
            placements?[token] = placement
        }
        return placements
    }

    func resolveSelection(
        pass: NiriLayoutPass,
        state: inout ViewportState,
        removal: RemovalContext,
        snapshot: NiriWorkspaceSnapshot
    ) -> (viewportNeedsRecalc: Bool, rememberedFocusToken: WindowToken?) {
        selectSurvivingWindow(pass: pass, state: &state, removal: removal, snapshot: snapshot)

        let viewportNeedsRecalc = controller?.mouseEventHandler.holdsSelectionScroll(in: pass.wsId) == true
            ? removal.removalResult.viewportNeedsRecalc
            : reconcileSelectionVisibility(pass: pass, state: &state, removal: removal, snapshot: snapshot)

        let rememberedFocusToken: WindowToken?
        if let selectedId = state.selectedNodeId,
           let selectedNode = pass.engine.findNode(by: selectedId, in: pass.wsId) as? NiriWindow,
           !snapshot.excludedTokens.contains(selectedNode.token)
        {
            rememberedFocusToken = selectedNode.token
        } else {
            rememberedFocusToken = nil
        }

        return (viewportNeedsRecalc, rememberedFocusToken)
    }

    func resolvePrimaryContainerSpansIfNeeded(pass: NiriLayoutPass) {
        pass.engine.resolvePrimaryContainerSpans(
            in: pass.wsId,
            workingFrame: pass.insetFrame,
            gaps: pass.gap,
            orientation: pass.orientation,
            motion: pass.motion
        )
    }

    func currentViewOrigin(pass: NiriLayoutPass, state: ViewportState) -> CGFloat? {
        let columns = pass.engine.columns(in: pass.wsId)
        guard !columns.isEmpty else { return nil }
        resolvePrimaryContainerSpansIfNeeded(pass: pass)
        let activeIndex = state.activeColumnIndex.clamped(to: 0 ... columns.count - 1)
        return state.containerPosition(
            at: activeIndex,
            containers: columns,
            gap: pass.gap,
            sizeKeyPath: pass.primarySpanKeyPath
        ) + state.viewOffset
    }

    private func selectSurvivingWindow(
        pass: NiriLayoutPass,
        state: inout ViewportState,
        removal: RemovalContext,
        snapshot: NiriWorkspaceSnapshot
    ) {
        state.displayRefreshRate = snapshot.displayRefreshRate
        let visibleWindowTokens = pass.windowTokens.filter { !snapshot.excludedTokens.contains($0) }

        if let finalSelectionId = removal.removalResult.finalSelectionId {
            state.selectedNodeId = finalSelectionId
        } else if let selectedId = state.selectedNodeId,
                  pass.engine.findNode(by: selectedId, in: pass.wsId) == nil
        {
            state.selectedNodeId = pass.engine.validateSelection(selectedId, in: pass.wsId)
        }

        if let selectedNodeId = state.selectedNodeId,
           let selectedWindow = pass.engine.findNode(by: selectedNodeId, in: pass.wsId) as? NiriWindow,
           snapshot.excludedTokens.contains(selectedWindow.token)
        {
            let neighbour = neighbourAfterExclusion(
                of: selectedWindow,
                pass: pass,
                excludedTokens: snapshot.excludedTokens
            )
            state.selectedNodeId = neighbour?.id
            if let neighbour {
                NiriLayoutTrace.record(.viewport, workspaceId: pass.wsId, {
                    "neighbour-after-exclusion from=\(selectedWindow.token.windowId) to=\(neighbour.token.windowId)"
                }())
            }
        }

        // Nothing selected: the focused window, else the first shown one. Not while the strip rests on the empty
        // desktop tile, nor while an edge is dragged (`idleFallbackSelection`).
        if let fallback = pass.engine.idleFallbackSelection(
            state: state,
            shownTokens: visibleWindowTokens,
            preferredFocusToken: snapshot.preferredFocusToken,
            in: pass.wsId
        ) {
            state.selectedNodeId = fallback
        }
    }

    private func neighbourAfterExclusion(
        of window: NiriWindow,
        pass: NiriLayoutPass,
        excludedTokens: Set<WindowToken>
    ) -> NiriWindow? {
        guard let column = pass.engine.column(of: window) else { return nil }
        let isShown: (NiriWindow) -> Bool = { !excludedTokens.contains($0.token) }
        let stack = column.windowNodes
        if let index = stack.firstIndex(where: { $0 === window }),
           let mate = stack[(index + 1)...].first(where: isShown) ?? stack[..<index].reversed().first(where: isShown)
        {
            return mate
        }
        let columns = pass.engine.columns(in: pass.wsId)
        guard let columnIndex = columns.firstIndex(where: { $0 === column }) else { return nil }
        let shownWindow: (NiriContainer) -> NiriWindow? = { $0.shownWindow(excluding: excludedTokens) }
        return columns[(columnIndex + 1)...].lazy.compactMap(shownWindow).first
            ?? columns[..<columnIndex].reversed().lazy.compactMap(shownWindow).first
    }

    private func reconcileSelectionVisibility(
        pass: NiriLayoutPass,
        state: inout ViewportState,
        removal: RemovalContext,
        snapshot: NiriWorkspaceSnapshot
    ) -> Bool {
        let isGestureOrAnimation = controller?.workspaceManager.animationDriver.hasMotion(in: pass.wsId) == true

        resolvePrimaryContainerSpansIfNeeded(pass: pass)

        let result = pass.engine.reconcileIdleViewport(
            NiriLayoutEngine.IdleViewportPass(
                scrollsSelection: !isGestureOrAnimation
                    && snapshot.isActiveWorkspace
                    && !removal.removalResult.visibilityWasCorrected
                    && (removal.removalResult.removedTokens.isEmpty
                        || removal.removalResult.fromIndexForVisibility != nil),
                settles: snapshot.excludedTokens.isEmpty
                    && removal.removalResult.removedColumnIndicesBefore.isEmpty
            ),
            context: pass.interactionContext,
            state: &state
        )
        return removal.removalResult.viewportNeedsRecalc || result.scrolled || result.settled
    }
}
