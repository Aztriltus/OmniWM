// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMIPC

extension WMController {
    func handleWindowSwitcherAction(_ action: WindowSwitcherAction, generation: UInt64) {
        if case .begin = action {
            guard settings.windowSwitcher.enabled else { return }
            windowSwitcherController.handle(action, generation: generation)
        } else {
            windowSwitcherControllerStorage?.handle(action, generation: generation)
        }
    }

    func updateWindowSwitcherSettings() {
        hotkeys.configureWindowSwitcher(settings.windowSwitcher.export())
        refreshHotkeyFailureSnapshots()
        guard !settings.windowSwitcher.enabled else { return }
        windowSwitcherControllerStorage?.shutdown()
        windowSwitcherControllerStorage = nil
    }

    func invalidateOverviewDeferredActionsForServiceStop() {
        windowActionHandlerStorage?.invalidateOverviewDeferredActionsForServiceStop()
    }

    func setPreventSleepEnabled(_ enabled: Bool, manager: SleepPreventionManager = .shared) {
        guard enabled != manager.awake.indefinite else { return }
        manager.perform(enabled ? .on : .off)
    }

    func performKeepAwake(_ command: ShellAwakeCommand, manager: SleepPreventionManager = .shared) {
        manager.perform(command)
        if settings.preventSleepEnabled != manager.awake.indefinite {
            settings.preventSleepEnabled = manager.awake.indefinite
        }
    }

    func toggleHiddenBarPanel(on monitorId: Monitor.ID? = nil, attachment: PopupAttachment? = nil) {
        statusBarController?.dismissPanel()
        hiddenBarController.toggleDrawer(
            on: hiddenBarMonitor(on: monitorId)?.id,
            placement: hiddenBarPanelPlacement(on: monitorId, attachment: attachment)
        )
    }

    private func hiddenBarMonitor(on monitorId: Monitor.ID?) -> Monitor? {
        let monitors = workspaceManager.monitors
        return monitors.first(where: { $0.id == monitorId })
            ?? currentMouseLocation().monitorApproximation(in: monitors)
            ?? monitors.first(where: \.isMain) ?? monitors.first
    }

    private func hiddenBarPanelPlacement(
        on monitorId: Monitor.ID?,
        attachment: PopupAttachment?
    ) -> HiddenBarPanelPlacement? {
        guard let monitor = hiddenBarMonitor(on: monitorId) else { return nil }
        if let attachment {
            return HiddenBarPanelPlacement(attachment: attachment, visibleFrame: monitor.visibleFrame)
        }
        let resolved = settings.workspaceBar.resolved(for: monitor)
        if isWorkspaceBarVisible(on: monitor, resolved: resolved),
           let placement = workspaceBarManager.hiddenBarPanelPlacement(on: monitor.id)
        {
            return placement
        }
        return HiddenBarPanelPlacement(
            attachment: PopupAttachment(
                anchor: CGPoint(x: monitor.frame.midX, y: monitor.visibleFrame.maxY)
            ),
            visibleFrame: monitor.visibleFrame
        )
    }

    func updateHiddenBarSettings() {
        hiddenBarController.applySettings()
    }

    func hiddenBarSystemSettingsAllowance() -> [String: Bool] {
        hiddenBarController.systemSettingsAllowance()
    }

    func toggleSystemStats() {
        let monitors = workspaceManager.monitors
        let pointer = NSEvent.mouseLocation.monitorApproximation(in: monitors)
        let main = monitors.first(where: \.isMain)
        _ = workspaceBarManager.toggleShellSystemStats(preferring: [pointer, main].compactMap(\.self) + monitors)
    }

    func openCommandPalette(mode: CommandPaletteMode? = nil) {
        #if OMNIWM_CONFIG_CALLBACK_TRACE
            ConfigScriptLatencyTrace.mark(.nativeCommand)
        #endif
        commandPaletteController.toggle(wmController: self, mode: mode)
    }

    func clipboardPaletteItems() -> [ClipboardPaletteItem] {
        clipboardHistoryService.paletteItems
    }

    func setClipboardHistoryEnabled(_ enabled: Bool) {
        settings.clipboard.historyEnabled = enabled
        syncClipboardHistoryService()
    }

    func copyClipboardItem(id: UUID, plainText: Bool = false) async -> Bool {
        await clipboardHistoryService.copyItemToPasteboard(id: id, plainText: plainText)
    }

    func clipboardItemPreview(id: UUID) async -> ClipboardPalettePreview? {
        await clipboardHistoryService.preview(id: id)
    }

    func setClipboardItemPinned(_ pinned: Bool, id: UUID) async -> [ClipboardPaletteItem] {
        await clipboardHistoryService.setPinned(pinned, id: id)
    }

    func deleteClipboardItem(id: UUID) async -> [ClipboardPaletteItem] {
        await clipboardHistoryService.deleteItem(id: id)
    }

    func clearClipboardHistory() async throws -> [ClipboardPaletteItem] {
        try await clipboardHistoryService.clearHistory()
    }

    func syncClipboardHistoryService() {
        clipboardHistoryService.updateConfiguration(clipboardHistoryConfiguration())
    }

    func openSponsorsWindow() {
        sponsorsWindowController.show()
    }

    func openMenuAnywhere() {
        windowActionHandler.openMenuAnywhere()
    }

    func openSettings() {
        settingsWindowController.show(settings: settings, controller: self)
    }

    @discardableResult
    func navigateToCommandPaletteWindow(_ handle: WindowHandle) -> Bool {
        windowActionHandler.navigateToExplicitlySelectedWindow(handle: handle)
    }

    func summonCommandPaletteWindowRight(
        _ handle: WindowHandle,
        anchorToken: WindowToken,
        anchorWorkspaceId: WorkspaceDescriptor.ID
    ) {
        windowActionHandler.summonWindowRight(
            handle: handle,
            anchorToken: anchorToken,
            anchorWorkspaceId: anchorWorkspaceId
        )
    }

    func toggleOverview() {
        windowActionHandler.toggleOverview()
    }

    func setOverviewEnabled(_ enabled: Bool) {
        if settings.overview.enabled != enabled {
            settings.overview.enabled = enabled
            guard settings.overview.enabled == enabled else { return }
        }
        if !enabled {
            windowActionHandlerStorage?.releaseOverviewController()
        }
        updateHotkeyBindings(settings.hotkeyBindings)
    }

    func handleOverviewHotkey(_ invocation: HotkeyInvocation) -> OverviewHotkeyDisposition {
        windowActionHandlerStorage?.handleOverviewHotkey(invocation) ?? .inactive
    }

    func updateOverviewSettings() {
        windowActionHandlerStorage?.updateOverviewSettings()
    }

    func isOverviewOpen() -> Bool {
        windowActionHandlerStorage?.isOverviewOpen() ?? false
    }
}
