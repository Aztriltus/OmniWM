// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import OmniWMAutomation
import OmniWMIPC

enum WindowAction: Equatable, Sendable {
    case focus
    case navigate
    case summonRight
    case close
    case moveColumn(NiriColumnMoveTarget)
    case placeInOwnColumn(Int)
    case toggleContainerFullPrimarySpan
    case setContainerPrimarySpan(NiriSizeChange)
    case setWindowPrimarySpan(NiriSizeChange)
    case cycleWindowPrimarySpan(forward: Bool)
    case setWindowSecondarySpan(NiriSizeChange)
    case resetWindowSecondarySpan
    case cycleWindowSecondarySpan(forward: Bool)
    case toggleColumnTabbed
    case toggleFloating
    case setFloatingFrame(FloatingFrameFields)
    case assignToScratchpad(ScratchpadIndex)

    fileprivate var refusesAttachedWindow: Bool {
        switch self {
        case .summonRight,
             .toggleFloating,
             .setFloatingFrame,
             .assignToScratchpad: true
        default: false
        }
    }
}

@MainActor
extension WMController {
    var automationRefusal: ExternalCommandResult? {
        guard isEnabled else { return .ignoredDisabled }
        guard !isOverviewOpen() else { return .ignoredOverview }
        return nil
    }

    func matchesAutomationFocus(_ token: WindowToken?, workspaceId: WorkspaceDescriptor.ID?) -> Bool {
        let manager = workspaceManager
        return activeWorkspace()?.id == workspaceId && manager.nativeManagedFocusToken == token
            && (manager.pendingFocusedToken == nil || manager.pendingFocusedToken == token)
    }

    func performWindowAction(
        _ action: WindowAction,
        on token: WindowToken
    ) -> ExternalCommandResult {
        if action.refusesAttachedWindow, isAttachedWindow(token) { return .attachedWindow }
        switch action {
        case .focus:
            return windowActionHandler.focusWindowFromBar(token: token) ? .executed : .notFound
        case .navigate:
            guard let handle = workspaceManager.handle(for: token) else { return .notFound }
            return windowActionHandler.navigateToWindow(handle: handle) ? .executed : .notFound
        case .summonRight:
            guard let handle = workspaceManager.handle(for: token) else { return .notFound }
            return windowActionHandler.summonWindowRight(handle: handle) ? .executed : .notFound
        case .close:
            guard let handle = workspaceManager.handle(for: token) else { return .notFound }
            return windowActionHandler.closeWindow(handle: handle) ? .executed : .windowActionFailed
        case let .moveColumn(target):
            return performNiriWindowAction(token) { $0.moveColumnPreservingFocus(containing: $1, target: target) }
        case let .placeInOwnColumn(slot):
            return performNiriWindowAction(token) { $0.placeWindowInOwnColumn(containing: $1, at: slot) }
        case .toggleContainerFullPrimarySpan:
            return performNiriWindowAction(token) { $0.toggleContainerFullPrimarySpan(target: .window($1)) }
        case let .setContainerPrimarySpan(change):
            return performNiriWindowAction(token) { $0.setContainerPrimarySpan(change, target: .window($1)) }
        case let .setWindowPrimarySpan(change):
            return performNiriWindowAction(token) { $0.setWindowPrimarySpan(change, target: .window($1)) }
        case let .cycleWindowPrimarySpan(forward):
            return performNiriWindowAction(token) { $0.cycleWindowPrimarySpan(forward: forward, target: .window($1)) }
        case let .setWindowSecondarySpan(change):
            return performNiriWindowAction(token) { $0.setWindowSecondarySpan(change, target: .window($1)) }
        case .resetWindowSecondarySpan:
            return performNiriWindowAction(token) { $0.resetWindowSecondarySpan(target: .window($1)) }
        case let .cycleWindowSecondarySpan(forward):
            return performNiriWindowAction(token) {
                $0.cycleWindowSecondarySpan(forward: forward, target: .window($1))
            }
        case .toggleColumnTabbed:
            return performNiriWindowAction(token) { $0.toggleColumnTabbed(target: .window($1)) }
        case .toggleFloating:
            return toggleFloating(token)
        case let .setFloatingFrame(fields):
            return setFloatingFrame(token, to: fields)
        case let .assignToScratchpad(index):
            return assignToScratchpad(token, index: index)
        }
    }

    private func isAttachedWindow(_ token: WindowToken) -> Bool {
        workspaceManager.withEntry(token) { $0.target.hostedMetadata?.role.parent != nil } == true
    }

    private func setFloatingFrame(_ token: WindowToken, to fields: FloatingFrameFields) -> ExternalCommandResult {
        let manager = workspaceManager
        guard let handle = manager.handle(for: token) else { return .notFound }
        let state = manager.withEntry(token) {
            (manager.isWindowSuppressedByMacOS($0), $0.floatingState?.lastFrame ?? $0.observedState.frame)
        }
        guard case let (suppressed, base)? = state, !suppressed, let frame = fields.frame(over: base) else {
            return .noChange
        }
        return placeFloatingWindow(handle, frame: frame) ? .executed : .noChange
    }

    private func toggleFloating(_ token: WindowToken) -> ExternalCommandResult {
        guard workspaceManager.entry(for: token) != nil else { return .notFound }
        return niriLayoutHandler.preservingFocusedColumnAnchor(for: token) {
            toggleWindowFloating(
                token,
                preferredMonitor: monitor(of: token),
                arrivesQuietly: token != focusedManagedTokenForCommand()
            )
        }
    }

    private func assignToScratchpad(_ token: WindowToken, index: ScratchpadIndex) -> ExternalCommandResult {
        let arrivesQuietly = token != focusedManagedTokenForCommand()
        if workspaceManager.scratchpadIndex(for: token) == index,
           workspaceManager.hiddenState(for: token)?.isScratchpad == true
        {
            return unassignScratchpadWindows([token], on: monitor(of: token)?.id, arrivesQuietly: arrivesQuietly)
        }
        return niriLayoutHandler.preservingFocusedColumnAnchor(for: token) {
            assignWindowToScratchpad(
                token,
                to: index,
                preferredMonitor: monitor(of: token),
                focusOrigin: .keyboardOrProgrammatic,
                arrivesQuietly: arrivesQuietly
            )
        }
    }

    private func performNiriWindowAction(
        _ token: WindowToken,
        _ action: (NiriLayoutHandler, WindowHandle) -> Bool
    ) -> ExternalCommandResult {
        let manager = workspaceManager
        guard let handle = manager.handle(for: token), let entry = manager.entry(for: token) else { return .notFound }
        guard manager.activeLayoutKind(for: entry.workspaceId) == .niri else { return .ignoredLayoutMismatch }
        guard entry.mode == .tiling,
              !manager.isWindowSuppressedByMacOS(token),
              let engine = niriEngine,
              !engine.isExcludedFromProjection(token, in: entry.workspaceId),
              engine.findNode(for: handle, in: entry.workspaceId) != nil
        else { return .noChange }
        return action(niriLayoutHandler, handle) ? .executed : .noChange
    }

    private func monitor(of token: WindowToken) -> Monitor? {
        workspaceManager.workspace(for: token).flatMap { workspaceManager.monitor(for: $0) }
    }
}
