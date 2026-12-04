// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

enum OverviewSelection: Equatable {
    case window(WindowHandle)
    case workspace(WorkspaceDescriptor.ID)
    /// The desktop tile itself, which can hold no window; the width keys step it.
    case desktopTile(WorkspaceDescriptor.ID)

    var windowHandle: WindowHandle? {
        guard case let .window(handle) = self else { return nil }
        return handle
    }

    func frame(in layout: OverviewLayout) -> CGRect? {
        switch self {
        case let .window(handle):
            layout.window(for: handle)?.overviewFrame
        case let .workspace(id):
            layout.workspaceSections.first { $0.workspaceId == id && $0.isEmpty }?.visibleFrame
        case let .desktopTile(id):
            layout.desktopTileFrame(in: id)
        }
    }
}

extension OverviewSelection {
    /// Overview opens on the strip's selection: the desktop tile when it is selected there, else the focused window.
    static func opening(
        selectedDesktopTile workspaceId: WorkspaceDescriptor.ID?,
        focusedWindow: WindowHandle?
    ) -> OverviewSelection? {
        if let workspaceId { return .desktopTile(workspaceId) }
        return focusedWindow.map(OverviewSelection.window)
    }

    /// What closing Overview on this selection does to the strip's desktop tile selection
    /// (`DesktopTileSelection`): picking the tile selects it there, picking a window takes the selection off it.
    var stripSelectionEvent: DesktopTileSelection.Event? {
        switch self {
        case .window: .windowFocused
        case let .desktopTile(workspaceId): .tileSelected(workspaceId)
        case .workspace: nil
        }
    }
}

extension OverviewLayout {
    func desktopTileFrame(in workspaceId: WorkspaceDescriptor.ID) -> CGRect? {
        niriColumnsByWorkspace[workspaceId]?.first(where: \.isDesktopTile)?.frame
    }
}

extension OverviewNavigation {
    static func selections(in layout: borrowing OverviewLayout, searching: Bool) -> [OverviewSelection] {
        var selections: [OverviewSelection] = []
        _ = findSelection(in: layout, searching: searching) { selection in
            selections.append(selection)
            return false
        }
        return selections
    }

    private static func findSelection(
        in layout: borrowing OverviewLayout,
        searching: Bool,
        where matches: (OverviewSelection) -> Bool
    ) -> OverviewSelection? {
        for section in layout.workspaceSections {
            // The desktop tile takes its place in strip order, before the windows of the columns after it; it is
            // not a search result.
            let columns = layout.niriColumnsByWorkspace[section.workspaceId] ?? []
            var tile: OverviewSelection?
            var beforeTile: Set<WindowHandle> = []
            if !searching, let tileIndex = columns.firstIndex(where: \.isDesktopTile) {
                tile = .desktopTile(section.workspaceId)
                beforeTile = Set(columns[..<tileIndex].flatMap(\.windowHandles))
            }
            if section.isEmpty, !searching {
                let selection = OverviewSelection.workspace(section.workspaceId)
                if matches(selection) { return selection }
            } else {
                for window in section.windows where window.matchesSearch {
                    if let pending = tile, !beforeTile.contains(window.handle) {
                        tile = nil
                        if matches(pending) { return pending }
                    }
                    let selection = OverviewSelection.window(window.handle)
                    if matches(selection) { return selection }
                }
            }
            if let tile, matches(tile) { return tile }
        }
        return nil
    }

    static func cycledSelection(
        in layout: OverviewLayout,
        from current: OverviewSelection?,
        forward: Bool,
        searching: Bool
    ) -> OverviewSelection? {
        let candidates = selections(in: layout, searching: searching)
        guard !candidates.isEmpty else { return nil }
        guard let current, let index = candidates.firstIndex(of: current) else { return candidates.first }
        let nextIndex = index + (forward ? 1 : -1)
        return candidates.indices.contains(nextIndex) ? candidates[nextIndex] : current
    }

    static func nextSelection(
        in layout: OverviewLayout,
        from current: OverviewSelection?,
        direction: Direction,
        searching: Bool
    ) -> OverviewSelection? {
        let candidates = selections(in: layout, searching: searching)
        guard let current, candidates.contains(current), let frame = current.frame(in: layout) else {
            return candidates.first
        }
        if direction == .left || direction == .right {
            return horizontalSelection(
                in: layout, from: current, frame: frame, movingLeft: direction == .left, candidates: candidates
            )
        }
        let movingUp = direction == .up
        let windowCandidate = current.windowHandle.flatMap {
            findNextWindow(in: layout, from: $0, direction: direction).map(OverviewSelection.window)
        }
        var best = windowCandidate
        var bestDistance = best?.frame(in: layout).map { abs($0.midY - frame.midY) } ?? .infinity
        var bestHorizontal = best?.frame(in: layout).map { abs($0.midX - frame.midX) } ?? .infinity
        for candidate in candidates where candidate != current {
            if let handle = candidate.windowHandle {
                if current.windowHandle != nil || layout.window(for: handle)?.isDisplayed != true { continue }
            }
            guard let candidateFrame = candidate.frame(in: layout) else { continue }
            let delta = candidateFrame.midY - frame.midY
            guard movingUp ? delta > 0 : delta < 0 else { continue }
            let distance = abs(delta)
            let horizontal = abs(candidateFrame.midX - frame.midX)
            if distance < bestDistance || (distance == bestDistance && horizontal < bestHorizontal) {
                best = candidate
                bestDistance = distance
                bestHorizontal = horizontal
            }
        }
        return best ?? current
    }
}

extension OverviewNavigation {
    /// Left or right from `current`: the nearest window as before, or the desktop tile when it is nearer on the same
    /// line. From the tile, the nearest window on its line past its edge.
    fileprivate static func horizontalSelection(
        in layout: OverviewLayout,
        from current: OverviewSelection,
        frame: CGRect,
        movingLeft: Bool,
        candidates: [OverviewSelection]
    ) -> OverviewSelection {
        let tiles = candidates.compactMap { candidate -> (OverviewSelection, CGRect)? in
            guard case .desktopTile = candidate, candidate != current,
                  let tileFrame = candidate.frame(in: layout),
                  // A window inside the tile does not step out to its own tile.
                  !tileFrame.contains(CGPoint(x: frame.midX, y: frame.midY)),
                  overlapsVertically(tileFrame, frame)
            else { return nil }
            let delta = tileFrame.midX - frame.midX
            return (movingLeft ? delta < 0 : delta > 0) ? (candidate, tileFrame) : nil
        }
        let window: (OverviewSelection, CGRect)? = if let handle = current.windowHandle {
            OverviewNavigation.findNextWindow(in: layout, from: handle, direction: movingLeft ? .left : .right)
                .flatMap { next in
                    next == handle ? nil : layout.window(for: next).map { (.window(next), $0.overviewFrame) }
                }
        } else if case .desktopTile = current {
            nearestWindow(in: layout, beside: frame, movingLeft: movingLeft, candidates: candidates)
        } else {
            nil
        }
        let options = tiles + (window.map { [$0] } ?? [])
        return options.min { abs($0.1.midX - frame.midX) < abs($1.1.midX - frame.midX) }?.0 ?? current
    }

    private static func nearestWindow(
        in layout: OverviewLayout,
        beside tile: CGRect,
        movingLeft: Bool,
        candidates: [OverviewSelection]
    ) -> (OverviewSelection, CGRect)? {
        var best: (OverviewSelection, CGRect)?
        for candidate in candidates {
            guard let handle = candidate.windowHandle, let window = layout.window(for: handle), window.isDisplayed
            else { continue }
            let frame = window.overviewFrame
            let beyond = movingLeft ? frame.midX < tile.minX : frame.midX > tile.maxX
            guard beyond, overlapsVertically(frame, tile) else { continue }
            if best.map({ abs(frame.midX - tile.midX) < abs($0.1.midX - tile.midX) }) ?? true {
                best = (candidate, frame)
            }
        }
        return best
    }

    private static func overlapsVertically(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY) > 1
    }
}
