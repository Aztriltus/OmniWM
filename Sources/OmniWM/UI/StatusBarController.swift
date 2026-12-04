// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Observation
import SwiftUI

/// The kind of screen in use, refreshed each time the menu opens.
@MainActor @Observable
final class StatusMenuModel {
    var screenKind = ScreenKind.laptop
}

/// The menu-bar icon and its menu: the screen in use with its options and Re-tile all, then pause, settings and quit.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    static let statusIconPointSize: CGFloat = 18
    static let menuWidth: CGFloat = 280

    private let settings: SettingsStore
    private weak var controller: WMController?
    private let model = StatusMenuModel()
    private var statusItem: NSStatusItem?
    private var pauseItem: NSMenuItem?
    private var retileItem: NSMenuItem?
    private var headerView: NSHostingView<StatusMenuHeader>?

    init(settings: SettingsStore, controller: WMController) {
        self.settings = settings
        self.controller = controller
        super.init()
    }

    func setup() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "ZmniWMStatusItem"
        item.button?.setAccessibilityLabel("ZmniWM")
        item.menu = makeMenu()
        statusItem = item
        refreshStatusItem()
    }

    func cleanup() {
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
    }

    func refreshStatusItem() {
        guard let button = statusItem?.button else { return }
        button.image = if controller?.isSecureInputIndicated == true {
            OmniWMBrandMark.secureInputStatusImage(pointSize: Self.statusIconPointSize, tint: .labelColor)
        } else {
            OmniWMBrandMark.statusItemImage(pointSize: Self.statusIconPointSize)
        }
        button.appearsDisabled = controller?.isTilingPaused == true
        button.setAccessibilityValue(
            controller?.isTilingPaused == true
                ? String(localized: "Paused")
                : controller?.isSecureInputIndicated == true ? String(localized: "Shortcuts limited") : nil
        )
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        let header = NSMenuItem()
        let hostingView = NSHostingView(rootView: StatusMenuHeader(settings: settings, model: model))
        hostingView.frame.size = CGSize(width: Self.menuWidth, height: hostingView.fittingSize.height)
        header.view = hostingView
        headerView = hostingView
        menu.addItem(header)

        let retile = NSMenuItem(
            title: String(localized: "Re-tile all"),
            action: #selector(retileAll),
            keyEquivalent: ""
        )
        retile.target = self
        menu.addItem(retile)
        retileItem = retile
        menu.addItem(.separator())

        let pause = NSMenuItem(
            title: String(localized: "Pause tiling"),
            action: #selector(togglePause),
            keyEquivalent: ""
        )
        pause.target = self
        menu.addItem(pause)
        pauseItem = pause

        let settingsItem = NSMenuItem(
            title: String(localized: "Settings…"),
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quit = NSMenuItem(
            title: String(localized: "Quit ZmniWM"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quit)
        return menu
    }

    func menuNeedsUpdate(_: NSMenu) {
        model.screenKind = controller?.activeScreenKind ?? .laptop
        // The header is the same height for every combination of options; this only catches a change of text size.
        if let headerView {
            headerView.layoutSubtreeIfNeeded()
            let height = headerView.fittingSize.height
            if abs(headerView.frame.height - height) > 0.5 {
                headerView.frame.size = CGSize(width: Self.menuWidth, height: height)
            }
        }
        retileItem?.isEnabled = controller?.canRetileAll == true
        pauseItem?.title = controller?.isTilingPaused == true
            ? String(localized: "Resume tiling")
            : String(localized: "Pause tiling")
    }

    @objc private func togglePause() {
        guard let controller else { return }
        controller.setTilingPaused(!controller.isTilingPaused)
    }

    @objc private func retileAll() {
        controller?.retileAll()
    }

    @objc private func openSettings() {
        controller?.openSettings()
    }
}

private struct StatusMenuHeader: View {
    let settings: SettingsStore
    let model: StatusMenuModel

    var body: some View {
        let profile = settings.profile(for: model.screenKind)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "ZmniWM")
                    .font(.headline)
                Spacer()
                Text(model.screenKind.screenTitle)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Text(ScreenOptionText.columnWidths)
                .font(.caption)
                .foregroundStyle(.secondary)
            DivisionToggles(profile: profile, onChange: settings.setProfile)
            Text(ScreenOptionText.newWindowWidth)
                .font(.caption)
                .foregroundStyle(.secondary)
            OpeningWidthChips(profile: profile, onChange: settings.setProfile)
            RowsChips(profile: profile, onChange: settings.setProfile)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: StatusBarController.menuWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
