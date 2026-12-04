// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation

@MainActor
final class OverviewInputHandler {
    enum KeyAction: Equatable {
        case dismissSelection
        case activateSelection
        case closeSelection
        case navigate(Direction)
        case cycleSelection(forward: Bool)
        case deleteBackward
        case appendToSearch(String)
        case consume
    }

    struct KeyHandlingResult: Equatable {
        let action: KeyAction
        let shouldConsume: Bool
    }

    private enum KeyCode {
        static let escape = UInt16(kVK_Escape)
        static let returnKey = UInt16(kVK_Return)
        static let keypadEnter = UInt16(kVK_ANSI_KeypadEnter)
        static let leftArrow = UInt16(kVK_LeftArrow)
        static let rightArrow = UInt16(kVK_RightArrow)
        static let downArrow = UInt16(kVK_DownArrow)
        static let upArrow = UInt16(kVK_UpArrow)
        static let delete = UInt16(kVK_Delete)
        static let tab = UInt16(kVK_Tab)
        static let closeWindow = UInt16(kVK_ANSI_W)
    }

    private weak var controller: OverviewController?
    private let projection: OverviewViewportProjection
    private let windowSession: OverviewWindowSession
    private let overviewSnapshot: OverviewSnapshot
    private var state: OverviewState {
        controller?.state ?? .closed
    }

    var searchQuery: String {
        get { projection.searchQuery }
        set { projection.searchQuery = newValue }
    }

    init(
        projection: OverviewViewportProjection,
        windowSession: OverviewWindowSession,
        snapshot: OverviewSnapshot
    ) {
        self.projection = projection
        self.windowSession = windowSession
        overviewSnapshot = snapshot
    }

    func connect(controller: OverviewController) {
        self.controller = controller
    }

    private func updateWindowDisplays(update: OverviewLayoutUpdate = .preserve, on monitorId: Monitor.ID? = nil) {
        windowSession.updateWindowDisplays(state: state, update: update, on: monitorId)
    }

    func handleMagnification(_ event: NSEvent) -> Bool {
        guard let pinch = OverviewPinch(event, pointer: { controller?.wmController?.currentMouseLocation() })
        else { return false }
        return windowSession.magnify(pinch)
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        handleKeyPress(OverviewKeyPress(event))
    }

    /// One key press, from the keyboard event tap (`OverviewKeyTap`) or, in the fallback, the key panel.
    @discardableResult
    func handleKeyPress(_ press: OverviewKeyPress) -> Bool {
        guard let controller else { return false }
        guard controller.state.isOpen else { return false }

        let result = Self.keyHandlingResult(
            keyCode: press.keyCode,
            modifierFlags: press.modifierFlags,
            charactersIgnoringModifiers: press.characters,
            isRepeat: press.isRepeat
        )
        guard result.shouldConsume else { return false }

        switch controller.state {
        case .closed:
            return false
        case .closing:
            return true
        case .opening:
            switch result.action {
            case .dismissSelection:
                dismissToSelection(animated: true)
            case .activateSelection:
                dismissToSelection(animated: true)
            case .closeSelection,
                 .navigate,
                 .cycleSelection,
                 .deleteBackward,
                 .appendToSearch,
                 .consume:
                break
            }
            return true
        case .open:
            break
        }

        performAction(result.action, controller: controller)
        return true
    }

    private func performAction(_ action: KeyAction, controller: OverviewController) {
        switch action {
        case .dismissSelection:
            // Escape during a drag puts everything back and keeps Overview open.
            if controller.hasActiveDragSession {
                controller.drag.cancelDrag()
                return
            }
            dismissToSelection(animated: true)
        case .activateSelection:
            activateSelectedWindow()
        case .closeSelection:
            closeSelectedWindow()
        case let .navigate(direction):
            navigateSelection(direction)
        case let .cycleSelection(forward):
            cycleSelection(forward: forward)
        case .deleteBackward:
            if !searchQuery.isEmpty {
                searchQuery = String(searchQuery.dropLast())
                updateSearchQuery(searchQuery)
            }
        case let .appendToSearch(text):
            searchQuery += text
            updateSearchQuery(searchQuery)
        case .consume:
            break
        }
    }

    static func keyHandlingResult(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        charactersIgnoringModifiers: @autoclosure () -> String?,
        isRepeat: Bool = false
    ) -> KeyHandlingResult {
        let relevantModifiers = modifierFlags.intersection([.shift, .command, .control, .option])
        switch (keyCode, relevantModifiers) {
        case (KeyCode.tab, []):
            return .init(action: .cycleSelection(forward: true), shouldConsume: true)
        case (KeyCode.tab, [.shift]):
            return .init(action: .cycleSelection(forward: false), shouldConsume: true)
        case (KeyCode.closeWindow, [.command]):
            return .init(action: isRepeat ? .consume : .closeSelection, shouldConsume: true)
        default:
            break
        }

        switch keyCode {
        case KeyCode.escape:
            guard !isRepeat else { return .init(action: .consume, shouldConsume: true) }
            return .init(action: .dismissSelection, shouldConsume: true)
        case KeyCode.returnKey,
             KeyCode.keypadEnter:
            guard relevantModifiers.isEmpty else { break }
            guard !isRepeat else { return .init(action: .consume, shouldConsume: true) }
            return .init(action: .activateSelection, shouldConsume: true)
        case KeyCode.leftArrow,
             KeyCode.rightArrow,
             KeyCode.downArrow,
             KeyCode.upArrow:
            guard relevantModifiers.isEmpty, let direction = navigationDirection(for: keyCode) else { break }
            return .init(action: .navigate(direction), shouldConsume: true)
        case KeyCode.delete:
            guard relevantModifiers.isEmpty else { break }
            return .init(action: .deleteBackward, shouldConsume: true)
        default:
            break
        }

        if relevantModifiers.isDisjoint(with: [.command, .control, .option]),
           let character = OverviewKeyText.filterCharacter(charactersIgnoringModifiers())
        {
            return .init(action: .appendToSearch(character), shouldConsume: true)
        }

        return .init(action: .consume, shouldConsume: true)
    }

    private static func navigationDirection(for keyCode: UInt16) -> Direction? {
        switch keyCode {
        case KeyCode.leftArrow: .left
        case KeyCode.rightArrow: .right
        case KeyCode.downArrow: .down
        case KeyCode.upArrow: .up
        default: nil
        }
    }

    func reset() {
        searchQuery = ""
    }
}

extension OverviewInputHandler {
    func handleHotkeyInvocation(_ invocation: HotkeyInvocation) -> OverviewHotkeyDisposition {
        guard state.isOpen else { return .inactive }

        switch invocation.action {
        case .overview:
            controller?.toggle()
            return .handled
        case .moveLeft,
             .moveRight,
             .moveUp,
             .moveDown:
            guard case .open = state,
                  controller?.hasActiveDragSession == false,
                  let selectedWindowHandle = projection.selectedWindowHandle
            else {
                return .handled
            }
            controller?.executeStructuralHotkey(invocation.action, selectedHandle: selectedWindowHandle)
            return .handled
        case .wider,
             .narrower:
            // Only the desktop tile is resized here: with no window in it, Overview is where it can be picked.
            guard case .open = state,
                  controller?.hasActiveDragSession == false,
                  case let .desktopTile(workspaceId) = projection.selection
            else {
                return .blocked
            }
            controller?.stepDesktopTileWidth(wider: invocation.action == .wider, in: workspaceId)
            return .handled
        default:
            return .blocked
        }
    }

    func selectTab(_ handle: WindowHandle, on monitorId: Monitor.ID) {
        guard case .open = state, controller?.hasActiveDragSession == false,
              projection.layoutsByMonitor[monitorId]?.window(for: handle)?.matchesSearch == true
        else { return }
        projection.activeInteractionMonitorId = monitorId
        projection.setSelectedWindowHandle(handle)
        projection.revealSelectedWindow(on: monitorId)
        updateWindowDisplays()
    }

    func selectAndActivateWindow(_ handle: WindowHandle) {
        guard case .open = state else { return }
        projection.setSelectedWindowHandle(handle)
        controller?.dismiss(reason: .selection, targetWindow: handle, animated: true)
    }

    func updateSearchQuery(_ query: String) {
        searchQuery = query
        projection.rebuildProjectedLayouts(revealingSelection: false)
        updateWindowDisplays()
    }

    func navigateSelection(_ direction: Direction, on monitorId: Monitor.ID? = nil) {
        guard case .open = state else { return }
        let result = projection.performSelectionNavigation(on: monitorId) { layout, selection in
            OverviewNavigation.nextSelection(
                in: layout,
                from: selection,
                direction: direction,
                searching: !searchQuery.isEmpty
            )
        }
        if result.changed {
            updateWindowDisplays(
                update: result.revealed ? .viewport : .preserve,
                on: projection.activeInteractionMonitorId
            )
        }
    }

    func cycleSelection(forward: Bool, on monitorId: Monitor.ID? = nil) {
        guard case .open = state else { return }
        let result = projection.performSelectionNavigation(on: monitorId) { layout, selection in
            OverviewNavigation.cycledSelection(
                in: layout,
                from: selection,
                forward: forward,
                searching: !searchQuery.isEmpty
            )
        }
        if result.changed {
            updateWindowDisplays(
                update: result.revealed ? .viewport : .preserve,
                on: projection.activeInteractionMonitorId
            )
        }
    }

    func activateSelectedWindow() {
        guard case .open = state, let selection = projection.selection else { return }
        switch selection {
        case let .window(handle): selectAndActivateWindow(handle)
        case let .workspace(id): controller?.activateWorkspace(id)
        case .desktopTile: dismissToSelection(animated: true)
        }
    }

    /// A click on the desktop tile's empty region: Overview closes with the tile selected on the strip.
    func pickDesktopTile(_ workspaceId: WorkspaceDescriptor.ID) {
        guard case .open = state, controller?.hasActiveDragSession == false else { return }
        projection.selection = .desktopTile(workspaceId)
        dismissToSelection(animated: true)
    }

    /// Closing picks what is selected: a window is focused, the desktop tile is selected on the strip (`dismiss` reads
    /// it from the projection, as it has no window).
    func selectionDismissal() -> (reason: OverviewController.OverviewDismissReason, targetWindow: WindowHandle?) {
        if case .desktopTile = projection.selection { return (.selection, nil) }
        guard let selectedWindowHandle = projection.selectedWindowHandle,
              overviewSnapshot.windows[selectedWindowHandle] != nil
        else { return (.cancel, nil) }
        return (.selection, selectedWindowHandle)
    }

    func dismissToSelection(animated: Bool) {
        let dismissal = selectionDismissal()
        controller?.dismiss(reason: dismissal.reason, targetWindow: dismissal.targetWindow, animated: animated)
    }

    func closeSelectedWindow() {
        guard case .open = state, let selectedWindowHandle = projection.selectedWindowHandle else { return }
        controller?.closeWindow(selectedWindowHandle)
    }
}
