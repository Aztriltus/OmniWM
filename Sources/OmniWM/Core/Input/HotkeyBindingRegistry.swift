// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

enum HotkeyBindingRegistry {
    private static let defaultBindings = DefaultHotkeyBindings.all()
    private static let bindingsByID = Dictionary(
        defaultBindings.map { ($0.id, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    static func defaults() -> [HotkeyBinding] {
        defaultBindings
    }

    static func command(for id: String) -> HotkeyCommand? {
        defaultBinding(for: id)?.command
    }

    static func defaultBinding(for id: String) -> HotkeyBinding? {
        if let binding = bindingsByID[id] { return binding }
        guard let spec = ActionCatalog.dynamicSpec(for: id) else { return nil }
        return HotkeyBinding(id: id, command: spec.command, binding: spec.defaultBinding)
    }

    static func makeBinding(id: String, binding: KeyBinding) -> HotkeyBinding? {
        guard let command = command(for: id) else { return nil }
        return HotkeyBinding(id: id, command: command, binding: binding)
    }

    static func makeBinding(id: String, trigger: HotkeyTrigger, modeKey: KeyBinding? = nil) -> HotkeyBinding? {
        guard let command = command(for: id) else { return nil }
        return HotkeyBinding(id: id, command: command, trigger: trigger, modeKey: modeKey)
    }

    private static let retiredActionIDs: Set<String> = [
        "openCommandPalette", "openMenuAnywhere", "toggleWorkspaceBarVisibility", "toggleHiddenBarPanel",
        "toggleSystemStats", "volumeUp", "volumeDown", "volumeMute", "mediaPlayPause", "mediaNext", "mediaPrevious",
        "workspaceBackAndForth", "moveWindowToWorkspaceUp", "moveWindowToWorkspaceDown", "moveColumnToWorkspaceUp",
        "moveColumnToWorkspaceDown", "focusWindowOrWorkspaceDown", "focusWindowOrWorkspaceUp",
        "moveWindowDownOrToWorkspaceDown", "moveWindowUpOrToWorkspaceUp", "toggleWorkspaceLayout", "renameWorkspace",
        "focusMonitorPrevious", "focusMonitorNext", "focusMonitorLast", "overview.nextDisplay",
        "overview.previousDisplay", "moveToRoot", "toggleSplit", "swapSplit", "moveColumn.up", "moveColumn.down",
        "preselectClear"
    ]

    private static let retiredActionPrefixes = [
        "openCommandPalette.", "palette.", "toggleShellWidget.", "openShellApp.", "newShellAppWindow.",
        "switchWorkspace.", "moveToWorkspace.", "moveColumnToWorkspace.", "switchWorkspaceSlot.",
        "moveToWorkspaceSlot.", "moveWorkspaceToMonitor.", "moveWindowToMonitor.", "swapWorkspaceWithMonitor.",
        "moveToWorkspaceOnMonitor.", "resizeGrow.", "resizeShrink.", "resizeFocusedWindow.", "resizeInDirection.",
        "preselect."
    ]

    private static func isRetiredActionID(_ id: String) -> Bool {
        retiredActionIDs.contains(id) || retiredActionPrefixes.contains { id.hasPrefix($0) }
    }

    static func resolve(_ persisted: [PersistedHotkeyBinding]) throws -> [HotkeyBinding] {
        var overrides: [String: PersistedHotkeyBinding] = [:]
        for entry in persisted {
            if isRetiredActionID(entry.id) { continue }
            guard let command = command(for: entry.id) else {
                if ActionCatalog.visibility(for: entry.id) == .unassignable {
                    throw HotkeyBindingResolutionError.unassignableActionID(entry.id)
                }
                throw HotkeyBindingResolutionError.unknownActionID(entry.id)
            }
            guard overrides[entry.id] == nil else {
                throw HotkeyBindingResolutionError.duplicateActionID(entry.id)
            }
            try validateSavedTrigger(entry.binding, modeKey: entry.modeKey, command: command, id: entry.id)
            overrides[entry.id] = entry
        }
        let takenTriggers = persisted.compactMap { entry in
            command(for: entry.id)?.isPresentationLocal == false ? entry.binding : nil
        }
        let staticBindings = defaultBindings.map { binding in
            HotkeyBinding(
                id: binding.id,
                command: binding.command,
                trigger: overrides[binding.id]?.binding ?? triggerForMissingEntry(binding, taken: takenTriggers),
                modeKey: overrides[binding.id]?.modeKey
            )
        }
        let dynamicBindings = persisted
            .filter { bindingsByID[$0.id] == nil }
            .compactMap { makeBinding(id: $0.id, trigger: $0.binding, modeKey: $0.modeKey) }
        return staticBindings + dynamicBindings
    }

    static let idsGivenTheirDefaultWhenMissing: Set<String> = ["undo", "redo"]

    private static func triggerForMissingEntry(_ binding: HotkeyBinding, taken: [HotkeyTrigger]) -> HotkeyTrigger {
        if binding.command.isPresentationLocal { return binding.binding }
        guard idsGivenTheirDefaultWhenMissing.contains(binding.id),
              !taken.contains(where: { $0.conflicts(with: binding.binding) })
        else { return .unassigned }
        return binding.binding
    }

    static func validateSavedTrigger(
        _ trigger: HotkeyTrigger, modeKey: KeyBinding?, command: HotkeyCommand, id: String
    ) throws {
        if command.isPresentationLocal {
            guard modeKey == nil, PresentationShortcuts.isValidLocalTrigger(trigger, for: command)
            else { throw HotkeyBindingResolutionError.invalidPresentationShortcut(id) }
        } else if trigger == .presentationDefault {
            throw HotkeyBindingResolutionError.invalidPresentationShortcut(id)
        }
    }

    static func canonicalizeTrigger(_ trigger: HotkeyTrigger) -> HotkeyTrigger {
        switch trigger {
        case .unassigned,
             .presentationDefault:
            return trigger
        case let .chord(binding):
            return binding.isUnassigned ? .unassigned : .chord(binding)
        case .mouseButton:
            return trigger
        }
    }

    static func canonicalizeModeKey(_ modeKey: KeyBinding?) -> KeyBinding? {
        guard let modeKey, !modeKey.isUnassigned else { return nil }
        return modeKey
    }

    static func retargetingHyperChords(
        _ bindings: [HotkeyBinding],
        to composition: HyperKeyModifiers
    ) -> [HotkeyBinding] {
        let encoded = bindings.map { ($0, $0.binding.humanReadableString) }
        KeySymbolMapper.setHyperKeyModifiers(composition)
        return encoded.map { binding, string in
            guard !binding.binding.isUnassigned,
                  let trigger = HotkeyTrigger.fromHumanReadable(string)
            else { return binding }
            return HotkeyBinding(id: binding.id, command: binding.command, trigger: trigger, modeKey: binding.modeKey)
        }
    }
}
