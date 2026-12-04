// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

/// Runs the shortcut table's actions.
@MainActor
final class CommandHandler {
    weak var controller: WMController?
    var frontmostAppPidProvider: (() -> pid_t?)?
    var frontmostFocusedWindowTokenProvider: (() -> WindowToken?)?

    init(controller: WMController) {
        self.controller = controller
    }

    @discardableResult
    func handleHotkeyInvocation(_ invocation: HotkeyInvocation) -> ExternalCommandResult {
        guard let controller else { return .notFound }
        return Self.handleHotkeyInvocation(invocation, controller: controller)
    }

    @discardableResult
    static func handleHotkeyInvocation(
        _ invocation: HotkeyInvocation,
        controller: WMController
    ) -> ExternalCommandResult {
        guard controller.commandsEnabled else { return .ignoredDisabled }
        controller.noteUserAction()
        if invocation.action == .overview, invocation.isRepeat {
            return .executed
        }
        switch controller.handleOverviewHotkey(invocation) {
        case .handled:
            return .executed
        case .blocked:
            return .ignoredOverview
        case .inactive:
            return perform(invocation.action, controller: controller)
        }
    }

    @discardableResult
    func perform(_ action: ShortcutAction) -> ExternalCommandResult {
        guard let controller else { return .notFound }
        return Self.perform(action, controller: controller)
    }

    private static func perform(_ action: ShortcutAction, controller: WMController) -> ExternalCommandResult {
        guard controller.commandsEnabled else { return .ignoredDisabled }
        guard !controller.isOverviewOpen() || action == .overview else { return .ignoredOverview }
        let changeStart = recordsLayoutChange(action) ? controller.niriLayoutHandler.activeLayoutChangeStart() : nil
        defer {
            if changeStart != nil {
                controller.niriLayoutHandler.recordLayoutChange(since: changeStart)
            }
        }
        let niri = controller.niriLayoutHandler
        // While the desktop tile is selected the width, move and undo keys act on it, empty or not.
        if let workspaceId = niri.selectedDesktopTileWorkspaceId() {
            let route = DesktopTileShortcutRoute.route(action)
            if route != .unchanged {
                niri.performDesktopTileShortcut(route, in: workspaceId)
                return .executed
            }
        }
        switch action {
        case .moveLeft: niri.moveWindow(direction: .left)
        case .moveRight: niri.moveWindow(direction: .right)
        case .moveUp: niri.moveWindow(direction: .up)
        case .moveDown: niri.moveWindow(direction: .down)
        case .wider: niri.stepContainerPrimarySpan(wider: true)
        case .narrower: niri.stepContainerPrimarySpan(wider: false)
        case .fullWidth: niri.toggleContainerFullPrimarySpan()
        case .fullscreen: niri.toggleFullscreen()
        case .tabs: _ = niri.toggleColumnTabbed(target: .focused)
        case .float: return controller.toggleFocusedWindowFloating()
        case .overview: controller.toggleOverview()
        case .undo: stepLayoutHistory(.undo, controller: controller)
        case .redo: stepLayoutHistory(.redo, controller: controller)
        }
        return .executed
    }

    /// Actions that change the arrangement and can be undone.
    static func recordsLayoutChange(_ action: ShortcutAction) -> Bool {
        switch action {
        case .moveLeft,
             .moveRight,
             .moveUp,
             .moveDown,
             .wider,
             .narrower,
             .fullWidth,
             .tabs:
            true
        case .fullscreen,
             .float,
             .overview,
             .undo,
             .redo:
            false
        }
    }

    private static func stepLayoutHistory(_ step: NiriLayoutHistoryDirection, controller: WMController) {
        let niri = controller.niriLayoutHandler
        guard let workspaceId = niri.layoutHistoryWorkspaceId() else { return }
        niri.stepLayoutHistory(step, in: workspaceId)
    }
}
