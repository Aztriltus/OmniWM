// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct SettingsFileModel: Codable, Equatable {
    var general: General
    var focus: SettingsExport.Focus
    var mouseWarp: SettingsExport.MouseWarp
    var routing: SettingsExport.Routing
    var monitors: Monitors?
    var gaps: SettingsExport.Gaps
    var niri: SettingsExport.Niri
    var dwindle: SettingsExport.Dwindle
    var borders: SettingsExport.Borders
    var overview: SettingsExport.Overview
    var keyboardModes: SettingsExport.KeyboardModes
    var gestures: SettingsExport.Gestures
    var statusBar: SettingsExport.StatusBar
    var statusMenu: SettingsExport.StatusMenu
    var scratchpads: SettingsExport.Scratchpads
    var appearance: Appearance
    var hotkeys: [HotkeyBinding]
    var workspaces: [WorkspaceConfiguration]
    var appRules: [AppRule]
    var monitorOrientationOverrides: [MonitorOrientationSettings]
    var monitorNiriOverrides: [MonitorNiriSettings]
    var monitorDwindleOverrides: [MonitorDwindleSettings]
    var monitorGapOverrides: [MonitorGapSettings]

    struct General: Codable, Equatable {
        var hotkeysEnabled: Bool
        var systemHyperTrigger: SystemHyperTrigger
        var hyperKeyModifiers: HyperKeyModifiers
        var defaultLayoutType: LayoutType
        var animationsEnabled: Bool
        var animationSpeed: Double?
        var slideWorkspaceSwitches: Bool?
        var showSecureInputExplanation: Bool?
        var language: String?
        var workspaceAutoBackAndForth: Bool?
        var workspaceSwitchWrapAround: Bool?
    }

    struct Monitors: Codable, Equatable {
        var ranking: [OutputId]
    }

    struct Appearance: Codable, Equatable {
        var tabRailAppIcons: Bool
    }
}

extension SettingsFileModel.General {
    fileprivate init(export: SettingsExport) {
        self.init(
            hotkeysEnabled: export.hotkeysEnabled,
            systemHyperTrigger: export.systemHyperTrigger,
            hyperKeyModifiers: export.hyperKeyModifiers,
            defaultLayoutType: export.defaultLayoutType,
            animationsEnabled: export.animationsEnabled,
            animationSpeed: AnimationSpeed.normalized(export.animationSpeed),
            slideWorkspaceSwitches: export.slideWorkspaceSwitches,
            showSecureInputExplanation: export.showSecureInputExplanation,
            language: export.language,
            workspaceAutoBackAndForth: export.workspaceAutoBackAndForth,
            workspaceSwitchWrapAround: export.workspaceSwitchWrapAround
        )
    }
}

extension SettingsFileModel.Appearance {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tabRailAppIcons = try container.decodeIfPresent(Bool.self, forKey: .tabRailAppIcons) ?? false
    }
}

extension SettingsFileModel {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        general = try container.decode(General.self, forKey: .general)
        KeySymbolMapper.setHyperKeyModifiers(general.hyperKeyModifiers)
        focus = try container.decode(SettingsExport.Focus.self, forKey: .focus)
        focus.edgeNavigationInterval = FocusSettings.normalizedEdgeNavigationInterval(focus.edgeNavigationInterval)
        mouseWarp = try container.decode(SettingsExport.MouseWarp.self, forKey: .mouseWarp)
        routing = try container.decode(SettingsExport.Routing.self, forKey: .routing)
        monitors = try container.decodeIfPresent(Monitors.self, forKey: .monitors)
        gaps = try container.decode(SettingsExport.Gaps.self, forKey: .gaps)
        niri = try container.decode(SettingsExport.Niri.self, forKey: .niri)
        niri.edgeGaps = niri.edgeGaps ?? true
        niri.moveWindowStacksIntoColumn = niri.moveWindowStacksIntoColumn ?? true
        dwindle = try container.decode(SettingsExport.Dwindle.self, forKey: .dwindle)
        borders = try container.decode(SettingsExport.Borders.self, forKey: .borders)
        overview = try container.decode(SettingsExport.Overview.self, forKey: .overview)
        keyboardModes = try Self.decodeOptionalTable(.keyboardModes, from: container) ?? .init()
        gestures = try container.decode(SettingsExport.Gestures.self, forKey: .gestures)
        statusBar = try container.decode(SettingsExport.StatusBar.self, forKey: .statusBar)
        statusMenu = try Self.decodeStatusMenu(from: container)
        scratchpads = try container.decode(SettingsExport.Scratchpads.self, forKey: .scratchpads)
        appearance = try container.decode(Appearance.self, forKey: .appearance)
        hotkeys = try Self.decodeHotkeys(from: container)
        workspaces = try container.decode([WorkspaceConfiguration].self, forKey: .workspaces)
        appRules = try container.decode([AppRule].self, forKey: .appRules)
        monitorOrientationOverrides = try container.decodeIfPresent(
            [MonitorOrientationSettings].self,
            forKey: .monitorOrientationOverrides
        ) ?? []
        monitorNiriOverrides = try container
            .decodeIfPresent([MonitorNiriSettings].self, forKey: .monitorNiriOverrides) ?? []
        monitorDwindleOverrides = try container.decodeIfPresent(
            [MonitorDwindleSettings].self,
            forKey: .monitorDwindleOverrides
        ) ?? []
        monitorGapOverrides = try container
            .decodeIfPresent([MonitorGapSettings].self, forKey: .monitorGapOverrides) ?? []
    }
}

extension SettingsFileModel {
    init(export: SettingsExport) {
        general = General(export: export)
        focus = export.focus
        focus.edgeNavigationInterval = FocusSettings.normalizedEdgeNavigationInterval(focus.edgeNavigationInterval)
        mouseWarp = export.mouseWarp
        routing = export.routing
        monitors = export.monitorRanking.isEmpty ? nil : Monitors(ranking: export.monitorRanking)
        gaps = export.gaps
        niri = export.niri
        dwindle = export.dwindle
        borders = export.borders
        overview = export.overview
        keyboardModes = export.keyboardModes
        gestures = export.gestures
        statusBar = export.statusBar
        statusMenu = export.statusMenu
        scratchpads = export.scratchpads
        appearance = Appearance(tabRailAppIcons: export.tabRailAppIcons)
        hotkeys = export.hotkeyBindings
        workspaces = export.workspaceConfigurations
        appRules = export.appRules
        monitorOrientationOverrides = export.monitorOrientationSettings
        monitorNiriOverrides = export.monitorNiriSettings
        monitorDwindleOverrides = export.monitorDwindleSettings
        monitorGapOverrides = export.monitorGapSettings
    }

    func toSettingsExport() -> SettingsExport {
        SettingsExport(
            hotkeysEnabled: general.hotkeysEnabled,
            focus: focus,
            mouseWarp: mouseWarp,
            routing: routing,
            monitorRanking: monitors?.ranking ?? [],
            gaps: gaps,
            niri: niri,
            workspaceConfigurations: workspaces,
            defaultLayoutType: general.defaultLayoutType,
            borders: borders,
            overview: overviewForExport(),
            keyboardModes: keyboardModes,
            workspaceAutoBackAndForth: general.workspaceAutoBackAndForth ?? false,
            workspaceSwitchWrapAround: general.workspaceSwitchWrapAround ?? true,
            hotkeyBindings: hotkeys,
            systemHyperTrigger: general.systemHyperTrigger,
            hyperKeyModifiers: general.hyperKeyModifiers,
            scratchpads: scratchpads,
            appRules: appRules,
            monitorOrientationSettings: monitorOrientationOverrides,
            monitorNiriSettings: monitorNiriOverrides,
            dwindle: dwindle,
            monitorDwindleSettings: monitorDwindleOverrides,
            monitorGapSettings: monitorGapOverrides,
            gestures: gesturesForExport(),
            statusBar: statusBarForExport(),
            statusMenu: statusMenuForExport(),
            animationsEnabled: general.animationsEnabled,
            animationSpeed: AnimationSpeed.normalized(general.animationSpeed ?? 1),
            slideWorkspaceSwitches: general.slideWorkspaceSwitches ?? false,
            showSecureInputExplanation: general.showSecureInputExplanation ?? true,
            language: general.language,
            tabRailAppIcons: appearance.tabRailAppIcons,
        )
    }

    private func overviewForExport() -> SettingsExport.Overview {
        var overview = overview
        overview.enabled = overview.enabled ?? true
        overview.matchFocusBorder = overview.matchFocusBorder ?? true
        overview.invertScrollDirection = overview.invertScrollDirection ?? false
        overview.mouseScrollSpeed = overview.mouseScrollSpeed ?? 1
        return overview
    }

    private static func decodeHotkeys(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> [HotkeyBinding] {
        let persisted = try container.decode([PersistedHotkeyBinding].self, forKey: .hotkeys)
        return try HotkeyBindingRegistry.resolve(persisted)
    }

    private static func decodeStatusMenu(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> SettingsExport.StatusMenu {
        try container.decodeIfPresent(SettingsExport.StatusMenu.self, forKey: .statusMenu) ?? .defaults()
    }

    private static func decodeOptionalTable<Table: Decodable>(
        _ key: CodingKeys,
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> Table? {
        try container.decodeIfPresent(Table.self, forKey: key)
    }

    private func statusMenuForExport() -> SettingsExport.StatusMenu {
        var statusMenu = statusMenu
        let defaults = SettingsExport.StatusMenu.defaults()
        statusMenu.showControls = statusMenu.showControls ?? defaults.showControls
        statusMenu.showControlHelp = statusMenu.showControlHelp ?? defaults.showControlHelp
        statusMenu.showMenuItems = statusMenu.showMenuItems ?? defaults.showMenuItems
        statusMenu.hiddenControls = statusMenu.hiddenControls ?? defaults.hiddenControls
        statusMenu.hiddenMenuItems = statusMenu.hiddenMenuItems ?? defaults.hiddenMenuItems
        return statusMenu
    }

    private func statusBarForExport() -> SettingsExport.StatusBar {
        var statusBar = statusBar
        statusBar.showIcon = statusBar.showIcon ?? true
        statusBar.showLayout = statusBar.showLayout ?? false
        statusBar.enabled = statusBar.enabled ?? true
        return statusBar
    }

    private func gesturesForExport() -> SettingsExport.Gestures {
        var gestures = gestures
        gestures.workspaceSwipeEdgeBehavior = gestures.workspaceSwipeEdgeBehavior ?? .cycle
        gestures.overviewGestureEnabled = gestures.overviewGestureEnabled ?? false
        gestures.overviewGestureFingerCount = gestures.overviewGestureFingerCount ?? .four
        gestures.windowMoveEnabled = gestures.windowMoveEnabled ?? false
        gestures.windowMoveFingerCount = gestures.windowMoveFingerCount ?? .four
        gestures.windowResizeEnabled = gestures.windowResizeEnabled ?? false
        gestures.windowResizeFingerCount = gestures.windowResizeFingerCount ?? .three
        gestures.windowMoveSensitivity = gestures.windowMoveSensitivity ?? SettingsExport.Gestures
            .defaultMoveSensitivity
        gestures.windowGestureSensitivity = gestures.windowGestureSensitivity ?? SettingsExport.Gestures
            .defaultResizeSensitivity
        gestures.dwindleGroupDragAcrossDisplays = gestures.dwindleGroupDragAcrossDisplays ?? .group
        return gestures
    }
}
