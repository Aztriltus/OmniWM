// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// Whether the desktop tile itself, rather than a window, is the strip's selection. Clicking the tile's empty area or
/// picking the tile in Overview selects it, with or without windows in it; focusing or pressing any window, or the
/// strip settling on another column, moves the selection away. Pure: events in, selection out.
///
/// The strip's own selection (`ViewportState.selectedNodeId`) always names a window, so it cannot say this. While the
/// tile is selected the strip's active column is the tile, and its selected window is the tile's own (or none when
/// the tile is empty), so everything that reads the selection sees the strip resting on the tile.
struct DesktopTileSelection: Equatable {
    enum Event: Equatable {
        /// The tile's empty area was clicked, or the tile was picked in Overview.
        case tileSelected(WorkspaceDescriptor.ID)
        /// A window was focused, pressed with the pointer, or picked in Overview.
        case windowFocused
        /// A swipe settled the strip; `onDesktopTile` when it rests on the tile.
        case stripSettled(WorkspaceDescriptor.ID, onDesktopTile: Bool)
    }

    private(set) var workspaceId: WorkspaceDescriptor.ID?

    /// Applies `event`; returns whether the selection changed.
    @discardableResult
    mutating func apply(_ event: Event) -> Bool {
        let previous = workspaceId
        switch event {
        case let .tileSelected(id):
            workspaceId = id
        case .windowFocused:
            workspaceId = nil
        case let .stripSettled(id, onDesktopTile):
            if !onDesktopTile, workspaceId == id { workspaceId = nil }
        }
        return workspaceId != previous
    }

    /// Whether the tile of `workspace` is selected. `activeColumnIsTile` is the strip's own view: when anything moved
    /// the strip's active column off the tile, the tile is no longer what is selected.
    func isSelected(in workspace: WorkspaceDescriptor.ID, activeColumnIsTile: Bool) -> Bool {
        workspaceId == workspace && activeColumnIsTile
    }
}

/// What a shortcut does to the selected desktop tile.
enum DesktopTileCommand: Equatable {
    /// Wider or narrower through the screen's widths; at either end nothing changes.
    case stepWidth(wider: Bool)
    case toggleFullWidth
    /// Reorders the tile among the columns; against the end of the strip nothing changes.
    case move(Direction)
}

/// Where a shortcut goes while the desktop tile is selected.
enum DesktopTileShortcutRoute: Equatable {
    /// The shortcut acts on the tile.
    case tile(DesktopTileCommand)
    /// Undo or redo, keeping the tile selected and no window focused.
    case history(NiriLayoutHistoryDirection)
    /// The shortcut means nothing for the tile and does nothing.
    case ignored
    /// The shortcut is not about the selection and runs as usual.
    case unchanged

    static func route(_ action: ShortcutAction) -> DesktopTileShortcutRoute {
        switch action {
        case .moveLeft: .tile(.move(.left))
        case .moveRight: .tile(.move(.right))
        case .wider: .tile(.stepWidth(wider: true))
        case .narrower: .tile(.stepWidth(wider: false))
        case .fullWidth: .tile(.toggleFullWidth)
        case .undo: .history(.undo)
        case .redo: .history(.redo)
        case .moveUp,
             .moveDown,
             .tabs,
             .fullscreen,
             .float:
            .ignored
        case .overview:
            .unchanged
        }
    }
}
