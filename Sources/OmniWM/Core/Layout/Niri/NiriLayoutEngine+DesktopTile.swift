// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// The desktop tile: one column of the strip that holds the user's floating windows. It orders, scrolls, widens and
/// animates like any column; inside it each window keeps its own place, stored relative to the tile's top-left corner.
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

    /// Puts the window in the desktop tile, making the tile when there is none. `arrivalSize` is the window's size
    /// now and `arrivalOrigin` where it is on screen; it is placed the next time the strip is laid out: where it is
    /// when that lies inside the tile, otherwise centred at its size.
    @discardableResult
    func addDesktopTileWindow(
        token: WindowToken,
        arrivalSize: CGSize?,
        arrivalOrigin: CGPoint? = nil,
        to workspaceId: WorkspaceDescriptor.ID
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
        let tile = ensureDesktopTile(in: workspaceId)
        let window = NiriWindow(token: token)
        window.tileArrivalSize = Self.usableSize(arrivalSize)
        window.tileArrivalOrigin = Self.usablePoint(arrivalOrigin)
        // A window coming back after leaving the strip (native fullscreen) returns to its own place and size.
        if let kept = state.takeDetachedTileFrame(for: token) {
            window.tileFrame = kept
            window.tileArrivalSize = nil
            window.tileArrivalOrigin = nil
            tile.desktopTileValidatedSize = nil
        }
        tile.appendChild(window)
        state.index(window)
        return window
    }

    /// Moves a tiled window into the desktop tile (Mod+G on a tiled window). Its column closes if it empties.
    func moveIntoDesktopTile(_ window: NiriWindow, arrivalSize: CGSize?, in workspaceId: WorkspaceDescriptor.ID) {
        assertSanctionedMutation()
        guard let column = findColumn(containing: window, in: workspaceId), !column.isDesktopTile else { return }
        cancelInteractions(for: [window.id], in: workspaceId)
        let tile = ensureDesktopTile(in: workspaceId)
        column.adjustActiveTileIdxForRemoval(of: window)
        window.stopMoveAnimations()
        window.sizingMode = .normal
        window.height = .default
        window.tileFrame = nil
        window.tileArrivalSize = Self.usableSize(arrivalSize) ?? Self.usableSize(window.frame?.size)
        window.tileArrivalOrigin = nil
        window.isHiddenInTabbedMode = false
        tile.appendChild(window)
        closeIfEmptied(column, in: workspaceId)
    }

    /// Takes a window out of the desktop tile into its own column right after the tile, at the screen's opening
    /// width (Mod+G on a floating window). The tile stays, empty or not.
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
        window.tileArrivalOrigin = nil
        column.appendChild(window)
    }

    /// Puts every window where its mode says it belongs: `members` (with each one's frame now) in the tile, every
    /// other token in `tokens` out of it. Makes the tile when the strip has none, and folds stray tile columns into
    /// one.
    func reconcileDesktopTile(
        members: [WindowToken: CGRect],
        tokens: [WindowToken],
        in workspaceId: WorkspaceDescriptor.ID
    ) {
        assertSanctionedMutation()
        ensureDesktopTile(in: workspaceId)
        guard let state = states[workspaceId] else { return }
        mergeDesktopTiles(in: workspaceId)
        for token in tokens {
            guard let window = state.nodesByToken[token] else { continue }
            let wantsTile = members[token] != nil
            if wantsTile, !isInDesktopTile(window) {
                moveIntoDesktopTile(window, arrivalSize: members[token]?.size, in: workspaceId)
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
            for window in column.windowNodes
                where window.tileFrame != nil || window.tileArrivalSize != nil || window.tileArrivalOrigin != nil
            {
                window.tileFrame = nil
                window.tileArrivalSize = nil
                window.tileArrivalOrigin = nil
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
        let minimumWidth = desktopTileMinimumWidth(tile)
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

    /// The least width the tile can take: its widest window's minimum width, plus the frame's border on each side
    /// (the tile's visible frame takes a border off each side, so the minimum has to fit inside that).
    func desktopTileMinimumWidth(_ tile: NiriContainer) -> CGFloat {
        (tile.windowNodes.map { $0.constraints.normalized().minSize.width }.max() ?? 0)
            + 2 * DesktopTileFrameGeometry.borderWidth
    }

    /// The user dragged or resized a window in the tile with the pointer and let go: keep where they put it,
    /// measured against the tile as it is drawn now and pulled back inside the frame. Returns the frame the window
    /// should have, or nil when the window is not in a laid-out, shown tile. The only way a member's place moves.
    @discardableResult
    func settleDesktopTilePointerMove(
        _ observed: CGRect,
        for token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> CGRect? {
        assertSanctionedMutation()
        guard let (window, _, rect) = shownDesktopTileMember(token, in: workspaceId) else { return nil }
        let settled = DesktopTileGeometry.clamped(
            observed,
            in: DesktopTileFrameGeometry.innerRect(tile: rect),
            minimumSize: window.constraints.normalized().minSize
        )
        window.tileFrame = DesktopTileGeometry.relative(settled, in: rect)
        window.tileArrivalSize = nil
        window.tileArrivalOrigin = nil
        return settled
    }

    /// The app resized its own window in the tile: take the new size, keep the window's top-left corner where it
    /// was in the tile, and pull it back inside. Returns whether the stored frame changed.
    @discardableResult
    func resizeDesktopTileMember(
        _ token: WindowToken,
        to size: CGSize,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> Bool {
        assertSanctionedMutation()
        guard size.hasFinitePositiveDimensions(),
              let (window, tile, _) = shownDesktopTileMember(token, in: workspaceId),
              let relative = window.tileFrame,
              let rect = tile.frame, rect.width > 1, rect.height > 1
        else { return false }
        let resized = DesktopTileGeometry.revalidated(
            DesktopTileGeometry.resized(relative, to: size),
            in: rect,
            minimumSize: window.constraints.normalized().minSize
        )
        guard resized != relative else { return false }
        window.tileFrame = resized
        return true
    }

    /// The window's stored relative frame, when it is a placed member of the tile.
    func desktopTileRelativeFrame(of token: WindowToken, in workspaceId: WorkspaceDescriptor.ID) -> CGRect? {
        guard let window = states[workspaceId]?.nodesByToken[token], isInDesktopTile(window) else { return nil }
        return window.tileFrame
    }

    private func shownDesktopTileMember(
        _ token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> (NiriWindow, NiriContainer, CGRect)? {
        guard let window = states[workspaceId]?.nodesByToken[token],
              let tile = window.parent as? NiriContainer, tile.isDesktopTile, !tile.isParked,
              let rect = tile.renderedFrame ?? tile.frame,
              rect.width > 1, rect.height > 1
        else { return nil }
        return (window, tile, rect)
    }

    /// Frames for the tile's windows. Each is derived, every pass, as the tile's rectangle as drawn plus the
    /// window's stored relative frame: no clamp, no observation, so the windows move rigidly with the tile and come
    /// back to the identical frame. The relative frames are checked against the tile only when its settled
    /// (canonical) size differs from the size they were last checked against (a width step, a screen change), not
    /// on animation ticks. Windows that have just joined are placed first: where they already are on screen when
    /// that lies inside the tile, otherwise centred at their own size and stepped past any window already exactly
    /// there.
    ///
    /// `placement.renderedRect` is the tile's true rectangle this pass, never tucked to the screen edge or parked:
    /// each window decides for itself whether it is on `screen` (`DesktopTileGeometry.placement`). One wholly off
    /// screen is parked through `hiddenHandles` on the side it left by, like a tiled window in an off-screen column;
    /// `tileHiddenSide` parks every window when the strip parks the whole tile. `frames` always carries the derived
    /// frame.
    func layoutDesktopTile(
        _ tile: NiriContainer,
        windows: [NiriWindow],
        placement: NiriContainerPlacement,
        scale: CGFloat,
        screen: CGRect,
        tileHiddenSide: HideSide?,
        result: inout LayoutResult
    ) {
        let canonical = placement.canonicalRect
        let rendered = placement.renderedRect
        tile.frame = canonical
        tile.renderedFrame = rendered
        guard !windows.isEmpty,
              canonical.width > 1, canonical.height > 1, rendered.width > 1, rendered.height > 1
        else { return }
        // While an edge of the tile's frame is being dragged its windows keep their stored places and may hang past
        // it; they are checked once, at the size the tile settles on.
        if tile.desktopTileValidatedSize != canonical.size, interactiveResize?.windowId != tile.id {
            for window in windows {
                guard let relative = window.tileFrame else { continue }
                window.tileFrame = DesktopTileGeometry.revalidated(
                    relative, in: canonical, minimumSize: window.constraints.normalized().minSize
                )
            }
            tile.desktopTileValidatedSize = canonical.size
        }
        // Arrival is placed against the tile where it settles, not where it is drawn while it scrolls into view: a
        // window that opens while the tile is off screen would otherwise be placed against a moving rectangle.
        let settledInner = DesktopTileFrameGeometry.innerRect(tile: canonical)
        var occupied = windows.compactMap { window in
            window.tileFrame.map { DesktopTileGeometry.absolute($0, in: canonical) }
        }
        for window in windows {
            if window.tileFrame == nil {
                let size = window.tileArrivalSize ?? CGSize(width: canonical.width / 2, height: canonical.height / 2)
                let placed = DesktopTileGeometry.arrived(
                    size: size,
                    origin: window.tileArrivalOrigin,
                    in: settledInner,
                    minimumSize: window.constraints.normalized().minSize,
                    occupied: occupied
                )
                window.tileFrame = DesktopTileGeometry.relative(placed, in: canonical)
                window.tileArrivalSize = nil
                window.tileArrivalOrigin = nil
                occupied.append(placed)
            }
            guard let relative = window.tileFrame else { continue }
            let renderedFrame = DesktopTileGeometry.derived(relative, in: rendered, scale: scale)
            window.frame = DesktopTileGeometry.derived(relative, in: canonical, scale: scale)
            window.renderedFrame = renderedFrame
            window.isHiddenInTabbedMode = false
            result.frames[window.token] = renderedFrame
            let placed = DesktopTileGeometry.placement(relative, in: rendered, screen: screen, scale: scale)
            if let side = placed.parkedSide ?? tileHiddenSide {
                result.hiddenHandles[window.token] = side
            }
        }
    }

    /// The tile's windows' relative frames were set from outside a layout pass (a drop, an undo, a screen's
    /// remembered arrangement): check them against the tile at the next pass.
    func invalidateDesktopTileValidation(in workspaceId: WorkspaceDescriptor.ID) {
        desktopTile(in: workspaceId)?.desktopTileValidatedSize = nil
    }

    /// The strip's desktop tile, made when there is none. It starts the way the user last left the tile on this kind
    /// of screen (`desktopTileMemory`: its width moved onto one the screen offers, full width, which end of the strip),
    /// and with nothing remembered at the screen's opening width, first. It is never removed after that; it keeps
    /// whatever place and width it is given.
    @discardableResult
    func ensureDesktopTile(in workspaceId: WorkspaceDescriptor.ID) -> NiriContainer {
        if let tile = desktopTile(in: workspaceId) { return tile }
        let root = ensureRoot(for: workspaceId)
        let tile = NiriContainer()
        tile.isDesktopTile = true
        let profile = screenProfile(in: workspaceId)
        let start = desktopTileMemory.start(for: profile)
        applyDesktopTileStart(start, profile: profile, to: tile)
        if monitorContaining(workspace: workspaceId) == nil { tile.desktopTileInitialShare = CGFloat(start.width.value) }
        if start.position == .first, let first = root.columns.first {
            root.insertBefore(tile, reference: first)
        } else {
            root.appendChild(tile)
            tile.desktopTileBelongsLast = start.position == .last && root.columns.count == 1
        }
        for column in root.columns {
            column.cachedWidth = 0
        }
        return tile
    }

    /// A tile made on an empty strip that is remembered at the end of it goes there as soon as the strip has another
    /// column, once; after that the user's own moves decide.
    func moveDesktopTileToRememberedEnd(in workspaceId: WorkspaceDescriptor.ID) {
        guard let tile = desktopTile(in: workspaceId), tile.desktopTileBelongsLast,
              let root = root(for: workspaceId)
        else { return }
        let strip = root.columns
        guard strip.count > 1 else { return }
        tile.desktopTileBelongsLast = false
        guard strip.first === tile else { return }
        root.appendChild(tile)
        for column in root.columns {
            column.cachedWidth = 0
        }
    }

    private func applyDesktopTileStart(
        _ start: DesktopTileMemory.Start,
        profile: ScreenProfile,
        to tile: NiriContainer
    ) {
        let share = CGFloat(start.width.value)
        let sizing = initialContainerSizingState(for: share)
        applyContainerSizingState(
            NiriContainerSizingState(
                width: sizing.width,
                presetWidthIndex: start.isFullWidth ? nil : profile.index(of: start.width.value),
                isFullWidth: start.isFullWidth,
                savedWidth: start.isFullWidth ? sizing.width : nil,
                hasManualSingleWindowWidthOverride: start.isFullWidth,
                height: sizing.height,
                isFullHeight: false,
                savedHeight: nil,
                hasManualSingleWindowHeightOverride: false
            ),
            to: tile
        )
    }

    /// The tile made before its screen was known (first launch: the workspace-to-monitor map did not exist yet) took
    /// its start width from a profile that may not have been the screen's. Once the screen is known, a tile still at
    /// that width takes the start width of the screen's own profile: the width remembered for its kind of screen, or
    /// its opening width. A tile the user or an arrangement has since given another width is left alone.
    ///
    /// This happens once: the mark is dropped the first time the screen is known, whatever the tile's width then,
    /// so a later settings refresh (every menu change and display event) cannot pull the tile to another width.
    func alignInitialDesktopTileWidth(in workspaceId: WorkspaceDescriptor.ID) {
        assertSanctionedMutation()
        guard monitorContaining(workspace: workspaceId) != nil,
              let tile = desktopTile(in: workspaceId),
              let initial = tile.desktopTileInitialShare
        else { return }
        tile.desktopTileInitialShare = nil
        guard case let .proportion(share) = tile.width, abs(share - initial) < 0.0005 else { return }
        let profile = screenProfile(in: workspaceId)
        let start = desktopTileMemory.start(for: profile)
        guard abs(CGFloat(start.width.value) - initial) >= 0.0005 || tile.isFullWidth != start.isFullWidth else {
            if !tile.isFullWidth { tile.presetWidthIdx = profile.index(of: start.width.value) }
            return
        }
        applyDesktopTileStart(start, profile: profile, to: tile)
        tile.desktopTileValidatedSize = nil
        for column in columns(in: workspaceId) {
            column.cachedWidth = 0
        }
    }

    /// Tells `onDesktopTileMemoryChange` when the tile's width, full width or end of the strip changed since the
    /// last look, on a screen that was already known and whose widths did not change in between. Run at the end of
    /// every engine mutation scope; it reads only. Not while the user is dragging a column edge or carrying a
    /// column, since the numbers then are mid-gesture; the first look after lets go sees the settled tile. A tile
    /// newly seen, or seen on another kind of screen, or under another set of widths (a settings change, a screen
    /// switch), only sets what later changes are measured against: the remembered shape is the one the user shaped.
    func observeDesktopTile() {
        guard onDesktopTileMemoryChange != nil, interactiveResize == nil, interactiveMove == nil,
              liveColumnMove == nil
        else { return }
        for workspaceId in states.keys {
            guard monitorContaining(workspace: workspaceId) != nil, let tile = desktopTile(in: workspaceId) else {
                observedDesktopTiles.removeValue(forKey: workspaceId)
                continue
            }
            let profile = screenProfile(in: workspaceId)
            let now = DesktopTileObservation(
                kind: profile.kind,
                widths: profile.widths,
                entry: desktopTileEntry(tile, profile: profile, in: workspaceId)
            )
            let previous = observedDesktopTiles.updateValue(now, forKey: workspaceId)
            guard let previous, previous.kind == now.kind, previous.widths == now.widths,
                  let entry = now.entry, entry != previous.entry, desktopTileMemory[now.kind] != entry
            else { continue }
            desktopTileMemory[now.kind] = entry
            onDesktopTileMemoryChange?(desktopTileMemory)
        }
    }

    /// The tile as it would be remembered, or nil while its width is not one the screen offers.
    func desktopTileEntry(
        _ tile: NiriContainer,
        profile: ScreenProfile,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> DesktopTileMemory.Entry? {
        let base = tile.isFullWidth ? (tile.savedWidth ?? tile.width) : tile.width
        guard case let .proportion(share) = base, let index = profile.index(of: Double(share)) else { return nil }
        let strip = columns(in: workspaceId)
        let isLast = strip.count > 1 && strip.last === tile
        return DesktopTileMemory.Entry(
            width: profile.widths[index], isFullWidth: tile.isFullWidth, position: isLast ? .last : .first
        )
    }

    /// Removes a column that `window` left when it holds nothing more; the desktop tile is never removed.
    private func closeIfEmptied(_ column: NiriContainer, in workspaceId: WorkspaceDescriptor.ID) {
        if column.windowNodes.isEmpty, !column.isDesktopTile {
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

    private static func usablePoint(_ point: CGPoint?) -> CGPoint? {
        guard let point, point.x.isFinite, point.y.isFinite else { return nil }
        return point
    }
}

/// What `NiriLayoutEngine.observeDesktopTile` saw of a strip's desktop tile.
struct DesktopTileObservation: Equatable {
    var kind: ScreenKind
    var widths: [ScreenFraction]
    var entry: DesktopTileMemory.Entry?
}
