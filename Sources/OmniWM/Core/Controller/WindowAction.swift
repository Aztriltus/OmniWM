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
    case toggleContainerFullPrimarySpan
    case setContainerPrimarySpan(NiriSizeChange)
    case setWindowPrimarySpan(NiriSizeChange)
    case cycleWindowPrimarySpan(forward: Bool)
    case setWindowSecondarySpan(NiriSizeChange)
    case resetWindowSecondarySpan
    case cycleWindowSecondarySpan(forward: Bool)
    case toggleColumnTabbed
    case toggleFloating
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
        switch action {
        case .focus:
            return windowActionHandler.focusManagedWindow(token: token) ? .executed : .notFound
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
        }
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

    private func performNiriWindowAction(
        _ token: WindowToken,
        _ action: (NiriLayoutHandler, WindowHandle) -> Bool
    ) -> ExternalCommandResult {
        let manager = workspaceManager
        guard let handle = manager.handle(for: token), let entry = manager.entry(for: token) else { return .notFound }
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
