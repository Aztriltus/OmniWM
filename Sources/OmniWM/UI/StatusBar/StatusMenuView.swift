// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Observation
import SwiftUI

struct StatusMenuHelpSelection: Equatable {
    private(set) var hoveredControl: StatusMenuControl?
    private(set) var focusedControl: StatusMenuControl?
    private(set) var presentedControl: StatusMenuControl?

    mutating func hoverEntered(_ control: StatusMenuControl) {
        hoveredControl = control
    }

    @discardableResult
    mutating func hoverExited(_ control: StatusMenuControl) -> Bool {
        guard hoveredControl == control else { return false }
        hoveredControl = nil
        return true
    }

    @discardableResult
    mutating func presentHovered(_ control: StatusMenuControl) -> Bool {
        guard hoveredControl == control else { return false }
        presentedControl = control
        return true
    }

    mutating func focusChanged(_ control: StatusMenuControl, isFocused: Bool) {
        if isFocused {
            focusedControl = control
            if hoveredControl == nil {
                presentedControl = control
            }
        } else if focusedControl == control {
            focusedControl = nil
            if hoveredControl == nil {
                presentedControl = nil
            }
        }
    }

    mutating func settleAfterHoverExit() {
        guard hoveredControl == nil else { return }
        presentedControl = focusedControl
    }

    mutating func reset() {
        hoveredControl = nil
        focusedControl = nil
        presentedControl = nil
    }
}

@MainActor
@Observable
final class StatusMenuHelpPresentation {
    typealias Sleep = @MainActor (Duration) async throws -> Void

    private enum DelayedTransition {
        case present(StatusMenuControl)
        case settle
    }

    private(set) var selection = StatusMenuHelpSelection()

    @ObservationIgnored
    private let sleep: Sleep

    @ObservationIgnored
    private(set) var transitionTask: Task<Void, Never>?

    init(sleep: @escaping Sleep = { try await Task<Never, Never>.sleep(for: $0) }) {
        self.sleep = sleep
    }

    func hoverChanged(_ control: StatusMenuControl, isHovered: Bool) {
        if isHovered {
            selection.hoverEntered(control)
            schedule(.present(control), after: .milliseconds(300))
            return
        }

        guard selection.hoverExited(control) else { return }
        schedule(.settle, after: .milliseconds(150))
    }

    func focusChanged(_ control: StatusMenuControl, isFocused: Bool) {
        let hasHoveredControl = selection.hoveredControl != nil
        selection.focusChanged(control, isFocused: isFocused)
        if !hasHoveredControl {
            transitionTask?.cancel()
            transitionTask = nil
        }
    }

    func reset() {
        transitionTask?.cancel()
        transitionTask = nil
        selection.reset()
    }

    private func schedule(_ transition: DelayedTransition, after delay: Duration) {
        transitionTask?.cancel()
        let sleep = sleep
        transitionTask = Task { @MainActor [weak self] in
            do {
                try await sleep(delay)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            switch transition {
            case let .present(control):
                selection.presentHovered(control)
            case .settle:
                selection.settleAfterHoverExit()
            }
            transitionTask = nil
        }
    }
}

struct StatusMenuPrimaryView: View {
    let model: StatusMenuModel

    @State private var helpPresentation = StatusMenuHelpPresentation()

    var body: some View {
        VStack(spacing: 0) {
            MenuHeader()
            MenuDivider()
            if model.isSecureInputIndicated {
                MenuActionRow(
                    icon: "lock.fill",
                    label: String(localized: "Secure Input is on"),
                    showChevron: true,
                    iconTint: Color(nsColor: .systemRed)
                ) {
                    model.showSecureInputExplanation()
                }
                MenuDivider()
            }
            if model.displaySpacesMode != .enabled {
                MenuInfoRow(
                    icon: "exclamationmark.triangle.fill",
                    label: model.displaySpacesMode == .disabled
                        ? String(localized: "Enable “Displays have separate Spaces”")
                        : String(localized: "Could not verify display Spaces setting")
                )
                MenuDivider()
            }
            if model.settings.statusMenu.showControls, !model.visibleToggleTiles.isEmpty {
                MenuSectionLabel(text: String(localized: "CONTROLS"))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(model.visibleToggleTiles) { tile in
                        MenuToggleTile(
                            control: tile.control,
                            isOn: tile.isOn,
                            onHoverChanged: handleHoverChanged,
                            onFocusChanged: handleFocusChanged
                        )
                    }
                }
                .padding(10)
                if model.settings.statusMenu.showControlHelp {
                    StatusMenuControlHelpCard(control: helpPresentation.selection.presentedControl)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                }
                MenuDivider()
            }
            if model.hasVisiblePrimaryRows {
                if model.isMenuItemVisible(.settings) {
                    MenuActionRow(icon: StatusMenuItem.settings.icon, label: StatusMenuItem.settings.title) {
                        model.openSettings()
                    }
                }
                if model.isMenuItemVisible(.appRules) {
                    MenuActionRow(icon: StatusMenuItem.appRules.icon, label: StatusMenuItem.appRules.title) {
                        model.openAppRules()
                    }
                }
                MenuDivider()
            }
        }
        .onChange(of: model.menuPresentationGeneration) { _, _ in
            helpPresentation.reset()
        }
        .onDisappear {
            helpPresentation.reset()
        }
    }

    private func handleHoverChanged(_ control: StatusMenuControl, _ isHovered: Bool) {
        helpPresentation.hoverChanged(control, isHovered: isHovered)
    }

    private func handleFocusChanged(_ control: StatusMenuControl, _ isFocused: Bool) {
        helpPresentation.focusChanged(control, isFocused: isFocused)
    }
}

struct StatusMenuFooterView: View {
    let model: StatusMenuModel

    var body: some View {
        VStack(spacing: 0) {
            MenuActionRow(icon: "power", label: String(localized: "Quit OmniWM"), isDestructive: true) {
                model.quit()
            }
        }
    }
}

struct StatusMenuAdvancedView: View {
    let model: StatusMenuModel

    var body: some View {
        VStack(spacing: 0) {
            MenuSectionLabel(text: String(localized: "SETTINGS FILE"))
            MenuActionRow(icon: "folder", label: String(localized: "Reveal Settings File")) {
                model.performSettingsFileAction(.reveal)
            }
            MenuActionRow(icon: "pencil", label: String(localized: "Edit Settings File")) {
                model.performSettingsFileAction(.open)
            }
        }
    }
}

struct StatusMenuHelpLinksView: View {
    let model: StatusMenuModel

    var body: some View {
        VStack(spacing: 0) {
            MenuActionRow(icon: "link", label: String(localized: "GitHub"), isExternal: true) {
                open("https://github.com/OmniNull/OmniWM")
            }
        }
    }

    private func open(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}
