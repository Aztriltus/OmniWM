// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMAutomation
import OmniWMIPC

extension CommandHandler {
    func perform(_ action: FocusNavigationAction, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .previous:
            controller.niriLayoutHandler.focusPreviousInNiri(observation: .init(
                frontmostAppPidProvider: frontmostAppPidProvider,
                frontmostFocusedWindowTokenProvider: frontmostFocusedWindowTokenProvider
            ))
        case .downOrLeft:
            controller.niriLayoutHandler.focusDownOrLeftInNiri()
        case .upOrRight:
            controller.niriLayoutHandler.focusUpOrRightInNiri()
        case let .windowInColumn(index):
            controller.niriLayoutHandler.focusWindowInColumnInNiri(index: index)
        case .windowTop:
            controller.niriLayoutHandler.focusWindowTopInNiri()
        case .windowBottom:
            controller.niriLayoutHandler.focusWindowBottomInNiri()
        case .windowDownOrTop:
            focusWindowWrapping(direction: .down)
        case .windowUpOrBottom:
            focusWindowWrapping(direction: .up)
        case .columnFirst:
            controller.niriLayoutHandler.focusColumnFirstInNiri()
        case .columnLast:
            controller.niriLayoutHandler.focusColumnLastInNiri()
        case let .column(index):
            controller.niriLayoutHandler.focusColumnInNiri(index: index)
        case .centerColumn:
            controller.niriLayoutHandler.centerColumn()
        case .centerVisibleColumns:
            controller.niriLayoutHandler.centerVisibleColumns()
        }
        return .executed
    }

    func perform(
        _ action: WindowMovementAction,
        controller: WMController,
        widening changeStart: inout NiriLayoutChangeStart?
    ) -> ExternalCommandResult {
        switch action {
        case .down:
            moveWindowWithinContainer(direction: .down)
        case .up:
            moveWindowWithinContainer(direction: .up)
        case .consumeOrExpelLeft:
            controller.niriLayoutHandler.consumeOrExpelWindow(direction: .left)
        case .consumeOrExpelRight:
            controller.niriLayoutHandler.consumeOrExpelWindow(direction: .right)
        case .consumeIntoColumn:
            controller.niriLayoutHandler.consumeWindowIntoColumn()
        case .expelFromColumn:
            controller.niriLayoutHandler.expelWindowFromColumn()
        }
        return .executed
    }

    func perform(_ action: ColumnAction, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .moveToFirst:
            controller.niriLayoutHandler.moveColumnToFirst()
        case .moveToLast:
            controller.niriLayoutHandler.moveColumnToLast()
        case let .moveToIndex(index):
            controller.niriLayoutHandler.moveColumn(toOneBasedIndex: index)
        case .toggleTabbed:
            toggleColumnTabbedInNiri()
        }
        return .executed
    }

    func perform(_ action: IPCFullscreenCommand, controller: WMController) -> ExternalCommandResult {
        if let token = controller.focusedManagedTokenForCommand(),
           controller.workspaceManager.entry(for: token)?.target.hostedMetadata?.role.parent != nil
        {
            return .attachedWindow
        }
        switch action {
        case .managed:
            toggleFullscreen()
        case .native:
            toggleNativeFullscreenForFocused()
        }
        return .executed
    }

    func perform(_ action: SizingAction, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .cycleSizeForward:
            layoutHandler(as: LayoutSizable.self)?.cycleSize(forward: true)
        case .cycleSizeBackward:
            layoutHandler(as: LayoutSizable.self)?.cycleSize(forward: false)
        case .cycleWindowPrimarySpanForward:
            controller.niriLayoutHandler.cycleWindowPrimarySpan(forward: true)
        case .cycleWindowPrimarySpanBackward:
            controller.niriLayoutHandler.cycleWindowPrimarySpan(forward: false)
        case .cycleWindowSecondarySpanForward:
            controller.niriLayoutHandler.cycleWindowSecondarySpan(forward: true)
        case .cycleWindowSecondarySpanBackward:
            controller.niriLayoutHandler.cycleWindowSecondarySpan(forward: false)
        case .toggleContainerFullPrimarySpan:
            controller.niriLayoutHandler.toggleContainerFullPrimarySpan()
        case .expandContainerToAvailablePrimarySpan:
            controller.niriLayoutHandler.expandContainerToAvailablePrimarySpan()
        case .resetWindowSecondarySpan:
            controller.niriLayoutHandler.resetWindowSecondarySpan()
        case let .resizeContainerPrimarySpan(grow):
            controller.niriLayoutHandler.setContainerPrimarySpan(
                niriResizeChange(grow: grow, controller: controller)
            )
        case let .resizeWindowPrimarySpan(grow):
            controller.niriLayoutHandler.setWindowPrimarySpan(
                niriResizeChange(grow: grow, controller: controller)
            )
        case let .resizeWindowSecondarySpan(grow):
            controller.niriLayoutHandler.setWindowSecondarySpan(
                niriResizeChange(grow: grow, controller: controller)
            )
        case let .setContainerPrimarySpan(change):
            controller.niriLayoutHandler.setContainerPrimarySpan(change)
        case let .setWindowPrimarySpan(change):
            controller.niriLayoutHandler.setWindowPrimarySpan(change)
        case let .setWindowSecondarySpan(change):
            controller.niriLayoutHandler.setWindowSecondarySpan(change)
        case .balanceSizes:
            layoutHandler(as: LayoutSizable.self)?.balanceSizes()
        case let .setVisibleContainers(count):
            return controller.setVisibleContainerCount(count) ? .executed : .noChange
        case .undo:
            stepLayoutHistory(undo: true, controller: controller)
        case .redo:
            stepLayoutHistory(undo: false, controller: controller)
        }
        return .executed
    }

    private func stepLayoutHistory(undo: Bool, controller: WMController) {
        let niri = controller.niriLayoutHandler
        guard let workspaceId = niri.layoutHistoryWorkspaceId() else { return }
        if controller.workspaceManager.activeLayoutKind(for: workspaceId) == .dwindle {
            controller.dwindleLayoutHandler.stepLayoutHistory(undo ? .undo : .redo, in: workspaceId)
        } else {
            niri.stepLayoutHistory(undo ? .undo : .redo, in: workspaceId)
        }
    }

    private func niriResizeChange(grow: Bool, controller: WMController) -> NiriSizeChange {
        .adjustProportion(CGFloat(controller.settings.niri.resizeStepPercent) * (grow ? 1 : -1))
    }

    func perform(_ action: DwindleAction, controller: WMController) -> ExternalCommandResult {
        let changed = switch action {
        case .moveToRoot:
            controller.dwindleLayoutHandler.moveToRootInDwindle()
        case .toggleSplit:
            controller.dwindleLayoutHandler.toggleSplitInDwindle()
        case .swapSplit:
            controller.dwindleLayoutHandler.swapSplitInDwindle()
        case let .resizeAlongAxis(orientation, grow):
            controller.dwindleLayoutHandler.resizeAlongAxisInDwindle(orientation: orientation, grow: grow)
        case let .resizeFocusedWindow(grow):
            controller.dwindleLayoutHandler.resizeFocusedWindowInDwindle(grow: grow)
        case let .resizeInDirection(direction):
            controller.dwindleLayoutHandler.resizeInDirectionInDwindle(direction: direction)
        case let .preselect(direction):
            controller.dwindleLayoutHandler.preselectInDwindle(direction: direction)
        case .preselectClear:
            controller.dwindleLayoutHandler.clearPreselectInDwindle()
        }
        return changed ? .executed : .noChange
    }

    func perform(_ action: ScratchpadAction, controller: WMController) -> ExternalCommandResult {
        switch action {
        case let .assign(index):
            guard let index = ScratchpadIndex(index) else { return .invalidArguments }
            return controller.assignFocusedWindowToScratchpad(index)
        case let .toggle(index):
            guard let index = ScratchpadIndex(index) else { return .invalidArguments }
            return controller.toggleScratchpad(index)
        }
    }

    func perform(_ action: IPCPresentationCommand, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .overview:
            guard controller.settings.overview.enabled else { return .ignoredDisabled }
            controller.toggleOverview()
        }
        return .executed
    }

    func toggleColumnTabbedInNiri() {
        controller?.niriLayoutHandler.toggleColumnTabbed(target: .focused)
    }
}
