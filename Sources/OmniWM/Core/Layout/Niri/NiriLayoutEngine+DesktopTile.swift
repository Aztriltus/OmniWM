// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// The desktop tile: one column of the strip that holds the user's floating windows. It orders, scrolls, widens and
/// animates like any column; inside it each window keeps its own place, stored as shares of the tile's rectangle.
extension NiriLayoutEngine {
    func desktopTile(in workspaceId: WorkspaceDescriptor.ID) -> NiriContainer? {
        columns(in: workspaceId).first(where: \.isDesktopTile)
    }

    func isInDesktopTile(_ window: NiriWindow) -> Bool {
        (window.parent as? NiriContainer)?.isDesktopTile == true
    }

    func isDesktopTileMember(_ token: WindowToken, in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        states[workspaceId]?.nodesByToken[token].map(isInDesktopTile) ?? false
    }

    /// Puts the window in the desktop tile, making the tile right of the focused column when there is none.
    /// `arrivalSize` is the window's size now; it is centred in the tile at that size the next time the strip is laid out.
    @discardableResult
    func addDesktopTileWindow(
        token: WindowToken,
        arrivalSize: CGSize?,
        to workspaceId: WorkspaceDescriptor.ID,
        focusedToken: WindowToken? = nil,
        selectedNodeId: NodeId? = nil
    ) -> NiriWindow {
        assertSanctionedMutation()
        let state = ensureState(for: workspaceId)
        if let existing = state.nodesByToken[token] {
            if !isInDesktopTile(existing) {
                moveIntoDesktopTile(existing, arrivalSize: arrivalSize, in: workspaceId)
            }
            return existing
        }
        openingWindows.remove(token)
        let tile = ensureDesktopTile(
            in: workspaceId,
            after: referenceColumn(in: workspaceId, focusedToken: focusedToken, selectedNodeId: selectedNodeId)
        )
        let window = NiriWindow(token: token)
        window.tileArrivalSize = Self.usableSize(arrivalSize)
        tile.appendChild(window)
        state.index(window)
        return window
    }

    /// Moves a tiled window into the desktop tile (Mod+G on a tiled window). Its column closes if it empties.
    func moveIntoDesktopTile(_ window: NiriWindow, arrivalSize: CGSize?, in workspaceId: WorkspaceDescriptor.ID) {
        assertSanctionedMutation()
        guard let column = findColumn(containing: window, in: workspaceId), !column.isDesktopTile else { return }
        cancelInteractions(for: [window.id], in: workspaceId)
        let tile = ensureDesktopTile(in: workspaceId, after: column)
        column.adjustActiveTileIdxForRemoval(of: window)
        window.stopMoveAnimations()
        window.sizingMode = .normal
        window.height = .default
        window.tileFrame = nil
        window.tileArrivalSize = Self.usableSize(arrivalSize) ?? Self.usableSize(window.frame?.size)
        window.isHiddenInTabbedMode = false
        tile.appendChild(window)
        closeIfEmptied(column, in: workspaceId)
    }

    /// Takes a window out of the desktop tile into its own column right after the tile, at the screen's opening
    /// width (Mod+G on a floating window). The tile closes when it empties.
    func moveOutOfDesktopTile(_ window: NiriWindow, in workspaceId: WorkspaceDescriptor.ID) {
        assertSanctionedMutation()
        guard let tile = findColumn(containing: window, in: workspaceId), tile.isDesktopTile,
              let root = root(for: workspaceId)
        else { return }
        cancelInteractions(for: [window.id], in: workspaceId)
        let column = NiriContainer()
        initializeNewContainerSizing(column, in: workspaceId)
        root.insertAfter(column, reference: tile)
        window.tileFrame = nil
        window.tileArrivalSize = nil
        column.appendChild(window)
        closeIfEmptied(tile, in: workspaceId)
    }

    /// Puts every window where its mode says it belongs: `members` (with each one's current size) in the tile,
    /// every other token in `tokens` out of it. Also folds stray tile columns into one.
    func reconcileDesktopTile(
        members: [WindowToken: CGSize],
        tokens: [WindowToken],
        in workspaceId: WorkspaceDescriptor.ID
    ) {
        assertSanctionedMutation()
        guard let state = states[workspaceId] else { return }
        mergeDesktopTiles(in: workspaceId)
        for token in tokens {
            guard let window = state.nodesByToken[token] else { continue }
            let wantsTile = members[token] != nil
            if wantsTile, !isInDesktopTile(window) {
                moveIntoDesktopTile(window, arrivalSize: members[token], in: workspaceId)
            } else if !wantsTile, isInDesktopTile(window) {
                moveOutOfDesktopTile(window, in: workspaceId)
            }
        }
    }

    func mergeDesktopTiles(in workspaceId: WorkspaceDescriptor.ID) {
        let tiles = columns(in: workspaceId).filter(\.isDesktopTile)
        guard let first = tiles.first else { return }
        for extra in tiles.dropFirst() {
            for window in extra.windowNodes {
                first.appendChild(window)
            }
            extra.remove()
        }
        for column in columns(in: workspaceId) where !column.isDesktopTile {
            for window in column.windowNodes where window.tileFrame != nil || window.tileArrivalSize != nil {
                window.tileFrame = nil
                window.tileArrivalSize = nil
            }
        }
    }

    /// Widens the tile to the narrowest of the screen's widths that fits its widest minimum window width.
    /// Returns whether the width changed.
    @discardableResult
    func fitDesktopTileWidth(in workspaceId: WorkspaceDescriptor.ID, workingSpan: CGFloat, gap: CGFloat) -> Bool {
        assertSanctionedMutation()
        guard let tile = desktopTile(in: workspaceId), !tile.isFullWidth,
              case let .proportion(share) = tile.width
        else { return false }
        let minimumWidth = tile.windowNodes.map { $0.constraints.normalized().minSize.width }.max() ?? 0
        let profile = screenProfile(in: workspaceId)
        guard let widened = DesktopTileGeometry.widenedShare(
            minimumWidth: minimumWidth,
            currentShare: share,
            widths: profile.widths.map { CGFloat($0.value) },
            workingSpan: workingSpan,
            gap: gap
        ) else { return false }
        tile.width = .proportion(widened)
        tile.presetWidthIdx = profile.index(of: Double(widened))
        tile.invalidateCachedPrimarySpan(orientation: .horizontal)
        return true
    }

    /// The user moved or resized a floating window: keep where they put it, pulled back inside the tile.
    /// Returns the frame the window should have, or nil when the window is not in a laid-out, shown tile.
    @discardableResult
    func adoptDesktopTileFrame(
        _ observed: CGRect,
        for token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> CGRect? {
        assertSanctionedMutation()
        guard let window = states[workspaceId]?.nodesByToken[token],
              let tile = window.parent as? NiriContainer, tile.isDesktopTile, !tile.isParked,
              let rect = tile.renderedFrame ?? tile.frame,
              rect.width > 1, rect.height > 1
        else { return nil }
        let adopted = DesktopTileGeometry.clamped(
            observed,
            in: rect,
            minimumSize: window.constraints.normalized().minSize
        )
        window.tileFrame = DesktopTileGeometry.normalized(adopted, in: rect)
        window.tileArrivalSize = nil
        return adopted
    }

    /// Frames for the tile's windows: each from its shares of the tile, kept inside the tile. Windows that have just
    /// joined are placed first, centred at their own size and stepped past any window already exactly there.
    func layoutDesktopTile(
        _ tile: NiriContainer,
        windows: [NiriWindow],
        placement: NiriContainerPlacement,
        scale: CGFloat,
        result: inout [WindowToken: CGRect]
    ) {
        let canonical = placement.canonicalRect
        let rendered = placement.renderedRect
        guard canonical.width > 1, canonical.height > 1 else { return }
        var occupied = windows.compactMap { window in
            window.tileFrame.map { DesktopTileGeometry.denormalized($0, in: canonical) }
        }
        for window in windows {
            let minimum = window.constraints.normalized().minSize
            if window.tileFrame == nil {
                let size = window.tileArrivalSize ?? CGSize(width: canonical.width / 2, height: canonical.height / 2)
                let placed = DesktopTileGeometry.placed(
                    size: size, in: canonical, minimumSize: minimum, occupied: occupied
                )
                window.tileFrame = DesktopTileGeometry.normalized(placed, in: canonical)
                window.tileArrivalSize = nil
                occupied.append(placed)
            }
            guard let relative = window.tileFrame else { continue }
            let canonicalFrame = DesktopTileGeometry.clamped(
                DesktopTileGeometry.denormalized(relative, in: canonical), in: canonical, minimumSize: minimum
            ).roundedToPhysicalPixels(scale: scale)
            let renderedFrame = DesktopTileGeometry.clamped(
                DesktopTileGeometry.denormalized(relative, in: rendered), in: rendered, minimumSize: minimum
            ).roundedToPhysicalPixels(scale: scale)
            window.frame = canonicalFrame
            window.renderedFrame = renderedFrame
            window.isHiddenInTabbedMode = false
            result[window.token] = renderedFrame
        }
    }

    private func ensureDesktopTile(
        in workspaceId: WorkspaceDescriptor.ID,
        after reference: NiriContainer?
    ) -> NiriContainer {
        if let tile = desktopTile(in: workspaceId) { return tile }
        let root = ensureRoot(for: workspaceId)
        let tile = NiriContainer()
        tile.isDesktopTile = true
        initializeNewContainerSizing(tile, in: workspaceId)
        if let reference, reference.parent === root {
            root.insertAfter(tile, reference: reference)
        } else {
            root.appendChild(tile)
        }
        return tile
    }

    private func referenceColumn(
        in workspaceId: WorkspaceDescriptor.ID,
        focusedToken: WindowToken?,
        selectedNodeId: NodeId?
    ) -> NiriContainer? {
        if let focusedToken, let node = states[workspaceId]?.nodesByToken[focusedToken] {
            return findColumn(containing: node, in: workspaceId)
        }
        if let selectedNodeId, let node = findNode(by: selectedNodeId, in: workspaceId), let found = column(of: node) {
            return found
        }
        return nil
    }

    private func closeIfEmptied(_ column: NiriContainer, in workspaceId: WorkspaceDescriptor.ID) {
        if column.windowNodes.isEmpty {
            let root = column.parent as? NiriRoot
            column.remove()
            for remaining in root?.columns ?? [] {
                remaining.cachedWidth = 0
            }
        } else if column.displayMode == .tabbed {
            column.clampActiveTileIdx()
            updateTabbedColumnVisibility(column: column)
        }
    }

    private static func usableSize(_ size: CGSize?) -> CGSize? {
        guard let size, size.width >= 1, size.height >= 1, size.width.isFinite, size.height.isFinite else { return nil }
        return size
    }
}
