// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct NiriWindowSpans: Equatable {
    let height: WeightedSize
    let windowWidth: WeightedSize
    let savedHeight: WeightedSize?
    let sizingMode: SizingMode

    init(_ window: NiriWindow, in column: NiriContainer) {
        height = window.height
        windowWidth = window.windowWidth
        savedHeight = window.savedHeight
        sizingMode = window.sizingMode
    }

    func restore(_ window: NiriWindow, engine: NiriLayoutEngine) {
        window.height = height
        window.windowWidth = windowWidth
        window.savedHeight = savedHeight
        engine.setSizingMode(sizingMode, for: window)
    }
}

struct NiriColumnSizing: Equatable {
    let sizing: NiriContainerSizingState
    let fittedWidth: CGFloat?
    let fittedHeight: CGFloat?
    let windows: [WindowToken: NiriWindowSpans]

    init(_ column: NiriContainer, engine: NiriLayoutEngine) {
        sizing = engine.containerSizingState(for: column)
        fittedWidth = column.fittedWidth
        fittedHeight = column.fittedHeight
        let nodes = column.windowNodes
        windows = nodes.reduce(into: [WindowToken: NiriWindowSpans](minimumCapacity: nodes.count)) { spans, node in
            let replaced = spans.updateValue(NiriWindowSpans(node, in: column), forKey: node.token)
            precondition(replaced == nil)
        }
    }

    func restore(to column: NiriContainer, engine: NiriLayoutEngine) {
        engine.applyContainerSizingState(sizing, to: column)
        column.fittedWidth = fittedWidth
        column.fittedHeight = fittedHeight
        for window in column.windowNodes {
            windows[window.token]?.restore(window, engine: engine)
        }
    }
}

struct NiriLayoutSnapshot {
    struct Column {
        let id: NodeId
        let windows: [WindowToken]
        let sizing: NiriColumnSizing
        let displayMode: ColumnDisplay
        let activeTile: Int
        /// The desktop tile, with each window's place in it relative to the tile's top-left corner, in points
        /// (`DesktopTileGeometry.relative`).
        var isDesktopTile = false
        var tileFrames: [WindowToken: CGRect] = [:]
        /// Windows of the desktop tile that are placed afresh, centred at this size, when the snapshot is restored.
        var tileArrivalSizes: [WindowToken: CGSize] = [:]

        /// Where floating windows sit inside the tile is not a layout change: moving one is not an undo step.
        func hasSameLayout(as other: Column) -> Bool {
            windows == other.windows
                && isDesktopTile == other.isDesktopTile
                && sizing == other.sizing
                && displayMode == other.displayMode
                && (displayMode == .normal || activeTile == other.activeTile)
        }

        func hasSameHeights(as other: Column) -> Bool {
            sizing.windows.mapValues(\.height) == other.sizing.windows.mapValues(\.height)
        }
    }

    let columns: [Column]
    let manualWidthColumnCount: Int?
    let manualHeightColumnCount: Int?
    let focused: WindowToken?

    static var empty: NiriLayoutSnapshot {
        NiriLayoutSnapshot(columns: [], manualWidthColumnCount: nil, manualHeightColumnCount: nil, focused: nil)
    }

    func hasSameLayout(as other: NiriLayoutSnapshot) -> Bool {
        columns.count == other.columns.count
            && zip(columns, other.columns).allSatisfy { $0.hasSameLayout(as: $1) }
            && manualWidthColumnCount == other.manualWidthColumnCount
            && manualHeightColumnCount == other.manualHeightColumnCount
    }
}

struct NiriLayoutStepTiming {
    let startedAt: TimeInterval
    let recordedAt: TimeInterval
    let sizesAtStart: [WindowToken: CGSize]
    let userActionCountAtStart: UInt64
}

struct NiriNewestLayoutStep {
    let timing: NiriLayoutStepTiming
    let before: NiriLayoutSnapshot
    let after: NiriLayoutSnapshot
}

struct NiriLayoutHistory {
    static let limit = 20

    private(set) var undoSnapshots: [NiriLayoutSnapshot] = []
    private(set) var redoSnapshots: [NiriLayoutSnapshot] = []
    private var newest: (timing: NiriLayoutStepTiming, after: NiriLayoutSnapshot)?

    var newestStep: NiriNewestLayoutStep? {
        guard let newest, let before = undoSnapshots.last else { return nil }
        return NiriNewestLayoutStep(timing: newest.timing, before: before, after: newest.after)
    }

    mutating func record(
        _ before: NiriLayoutSnapshot,
        after: NiriLayoutSnapshot? = nil,
        timing: NiriLayoutStepTiming? = nil
    ) {
        Self.push(before, onto: &undoSnapshots)
        redoSnapshots.removeAll()
        newest = timing.flatMap { timing in after.map { (timing, $0) } }
    }

    func last(_ direction: NiriLayoutHistoryDirection) -> NiriLayoutSnapshot? {
        direction == .undo ? undoSnapshots.last : redoSnapshots.last
    }

    mutating func pop(_ direction: NiriLayoutHistoryDirection) -> NiriLayoutSnapshot? {
        direction == .undo ? popUndo() : popRedo()
    }

    mutating func popUndo() -> NiriLayoutSnapshot? {
        newest = nil
        return undoSnapshots.popLast()
    }

    mutating func popRedo() -> NiriLayoutSnapshot? {
        newest = nil
        return redoSnapshots.popLast()
    }

    mutating func pushUndo(_ snapshot: NiriLayoutSnapshot) {
        Self.push(snapshot, onto: &undoSnapshots)
    }

    mutating func pushRedo(_ snapshot: NiriLayoutSnapshot) {
        Self.push(snapshot, onto: &redoSnapshots)
    }

    private static func push(_ snapshot: NiriLayoutSnapshot, onto list: inout [NiriLayoutSnapshot]) {
        list.append(snapshot)
        if list.count > Self.limit {
            list.removeFirst(list.count - Self.limit)
        }
    }
}

enum NiriLayoutHistoryDirection {
    case undo
    case redo
}

struct NiriLayoutHistoryStep {
    let focused: WindowToken?
}

extension NiriLayoutEngine {
    func layoutSnapshot(in workspaceId: WorkspaceDescriptor.ID, focused: WindowToken?) -> NiriLayoutSnapshot? {
        guard let root = root(for: workspaceId),
              !root.columns.contains(where: { $0.isLiveDropSpace || $0.isLiveHomeSpot })
        else { return nil }
        let workspace = ensureState(for: workspaceId)
        return NiriLayoutSnapshot(
            columns: root.columns.map(layoutSnapshotColumn),
            manualWidthColumnCount: workspace.manualWidthColumnCount,
            manualHeightColumnCount: workspace.manualHeightColumnCount,
            focused: focused
        )
    }

    func layoutSnapshotColumn(_ column: NiriContainer) -> NiriLayoutSnapshot.Column {
        NiriLayoutSnapshot.Column(
            id: column.id,
            windows: column.windowNodes.map(\.token),
            sizing: NiriColumnSizing(column, engine: self),
            displayMode: column.displayMode,
            activeTile: column.activeTileIdx,
            isDesktopTile: column.isDesktopTile,
            tileFrames: column.isDesktopTile
                ? column.windowNodes.reduce(into: [WindowToken: CGRect]()) { frames, window in
                    frames[window.token] = window.tileFrame
                }
                : [:]
        )
    }

    func newestLayoutStep(in workspaceId: WorkspaceDescriptor.ID) -> NiriNewestLayoutStep? {
        states[workspaceId]?.layoutHistory.newestStep
    }

    func windowSizes(in workspaceId: WorkspaceDescriptor.ID) -> [WindowToken: CGSize] {
        let windows = root(for: workspaceId)?.allWindows ?? []
        return windows.reduce(into: [WindowToken: CGSize](minimumCapacity: windows.count)) { sizes, window in
            sizes[window.token] = window.frame?.size
        }
    }

    func recordLayoutChange(
        in workspaceId: WorkspaceDescriptor.ID,
        since before: NiriLayoutSnapshot?,
        timing: NiriLayoutStepTiming? = nil
    ) {
        guard let before,
              let after = layoutSnapshot(in: workspaceId, focused: nil),
              !after.hasSameLayout(as: before)
        else { return }
        ensureState(for: workspaceId).layoutHistory.record(before, after: after, timing: timing)
    }

    func forgetLastRedo(in workspaceId: WorkspaceDescriptor.ID) {
        _ = states[workspaceId]?.layoutHistory.popRedo()
    }

    func clearLayoutHistory(in workspaceId: WorkspaceDescriptor.ID) {
        states[workspaceId]?.layoutHistory = NiriLayoutHistory()
    }

    func stepLayoutHistory(
        _ direction: NiriLayoutHistoryDirection,
        in workspaceId: WorkspaceDescriptor.ID,
        focused: WindowToken?
    ) -> NiriLayoutHistoryStep? {
        let workspace = ensureState(for: workspaceId)
        var history = workspace.layoutHistory
        defer { workspace.layoutHistory = history }
        while let entry = history.last(direction) {
            _ = history.pop(direction)
            guard let current = layoutSnapshot(in: workspaceId, focused: focused) else { return nil }
            // Undo covers the tile's place and width, not where floating windows were moved inside it.
            guard restoreLayoutSnapshot(entry, in: workspaceId, restoresTileFrames: false),
                  let restored = layoutSnapshot(in: workspaceId, focused: nil),
                  !restored.hasSameLayout(as: current)
            else { continue }
            switch direction {
            case .undo: history.pushRedo(current)
            case .redo: history.pushUndo(current)
            }
            let present = Set(root(for: workspaceId)?.allWindows.map(\.token) ?? [])
            return NiriLayoutHistoryStep(focused: entry.focused.flatMap { present.contains($0) ? $0 : nil })
        }
        return nil
    }

    @discardableResult
    func restoreLayoutSnapshot(
        _ snapshot: NiriLayoutSnapshot,
        in workspaceId: WorkspaceDescriptor.ID,
        restoresTileFrames: Bool = true
    ) -> Bool {
        guard let root = root(for: workspaceId) else { return false }
        let windows = Dictionary(root.allWindows.map { ($0.token, $0) }, uniquingKeysWith: { first, _ in first })
        return restoreLayoutSnapshot(
            snapshot, in: workspaceId, root: root, windows: windows, restoresTileFrames: restoresTileFrames
        )
    }

    @discardableResult
    func restoreLayoutSnapshot(
        _ snapshot: NiriLayoutSnapshot,
        in workspaceId: WorkspaceDescriptor.ID,
        arrivals: borrowing [NiriWindow]
    ) -> Bool {
        let workspace = ensureState(for: workspaceId)
        let root = workspace.root
        guard !arrivals.isEmpty else { return restoreLayoutSnapshot(snapshot, in: workspaceId) }
        var windows = Dictionary(root.allWindows.map { ($0.token, $0) }, uniquingKeysWith: { first, _ in first })
        for index in arrivals.indices { windows[arrivals[index].token] = arrivals[index] }
        let restored = restoreLayoutSnapshot(snapshot, in: workspaceId, root: root, windows: consume windows)
        for index in arrivals.indices where arrivals[index].parent?.parent === root { workspace.index(arrivals[index]) }
        return restored
    }

    private func restoreLayoutSnapshot(
        _ snapshot: NiriLayoutSnapshot,
        in workspaceId: WorkspaceDescriptor.ID,
        root: NiriRoot,
        windows: consuming [WindowToken: NiriWindow],
        restoresTileFrames: Bool = true
    ) -> Bool {
        // A window's mode decides whether it is in the desktop tile; a snapshot never moves it in or out.
        let wanted = snapshot.columns.compactMap { column -> (NiriLayoutSnapshot.Column, [NiriWindow])? in
            let present = column.windows.compactMap { windows[$0] }.filter { window in
                window.parent == nil || isInDesktopTile(window) == column.isDesktopTile
            }
            // The desktop tile is kept even when it holds no window.
            return present.isEmpty && !column.isDesktopTile ? nil : (column, present)
        }
        guard !wanted.isEmpty else { return false }

        let current = root.columns
        let existing = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        // There is one desktop tile: the snapshot's tile is the strip's tile whatever its id.
        let currentTile = current.first(where: \.isDesktopTile)
        let placed = wanted.map { column, present in
            (column, present, existing[column.id] ?? (column.isDesktopTile ? currentTile : nil) ?? NiriContainer())
        }
        for (column, present, container) in placed {
            container.isDesktopTile = column.isDesktopTile
            for (index, window) in present.enumerated()
                where window.parent !== container || container.children.firstIndex(where: { $0 === window }) != index
            {
                container.insertChild(window, at: index)
            }
        }

        var order = placed.map(\.2)
        let kept = Set(order.map(\.id))
        for (index, column) in current.enumerated()
            where !kept.contains(column.id) && (!column.windowNodes.isEmpty || column.isDesktopTile)
        {
            let previous = current[..<index].reversed().first { candidate in order.contains { $0 === candidate } }
            let at = previous.flatMap { previous in order.firstIndex { $0 === previous } }.map { $0 + 1 } ?? 0
            order.insert(column, at: at)
        }
        for (index, column) in order.enumerated() {
            root.insertChild(column, at: index)
        }
        for column in root.columns where column.windowNodes.isEmpty && !column.isDesktopTile {
            column.remove()
        }

        for (column, _, container) in placed {
            column.sizing.restore(to: container, engine: self)
            container.displayMode = column.isDesktopTile ? .normal : column.displayMode
            container.setActiveTileIdx(column.activeTile)
            updateTabbedColumnVisibility(column: container)
            if column.isDesktopTile, restoresTileFrames {
                for window in container.windowNodes {
                    if let frame = column.tileFrames[window.token] {
                        window.tileFrame = frame
                        window.tileArrivalSize = nil
                        window.tileArrivalOrigin = nil
                    } else if let size = column.tileArrivalSizes[window.token] {
                        window.tileFrame = nil
                        window.tileArrivalSize = size
                        window.tileArrivalOrigin = nil
                    }
                }
                container.desktopTileValidatedSize = nil
            }
        }
        mergeDesktopTiles(in: workspaceId)
        let workspace = ensureState(for: workspaceId)
        workspace.manualWidthColumnCount = snapshot.manualWidthColumnCount
        workspace.manualHeightColumnCount = snapshot.manualHeightColumnCount
        return true
    }
}

struct NiriDrawnLayout {
    let frames: [WindowToken: CGRect]
    let columnWidths: [(column: NiriContainer, width: CGFloat)]
    let hidden: Set<WindowToken>
}

extension NiriLayoutEngine {
    func drawnLayout(in workspaceId: WorkspaceDescriptor.ID) -> NiriDrawnLayout {
        let windows = root(for: workspaceId)?.allWindows ?? []
        return NiriDrawnLayout(
            frames: captureWindowFrames(in: workspaceId),
            columnWidths: columns(in: workspaceId).compactMap { column in
                column.cachedWidth > 0 ? (column, column.cachedWidth) : nil
            },
            hidden: Set(windows.filter(\.isHiddenInTabbedMode).map(\.token))
        )
    }

    func animateRestoredWidths(
        from drawn: NiriDrawnLayout,
        settled: [WindowToken: CGRect],
        context: NiriInteractionContext
    ) {
        guard context.orientation == .horizontal else { return }
        for column in columns(in: context.workspaceId) where column.cachedWidth > 0 {
            let target = column.cachedWidth
            let start = drawn.columnWidths.first { $0.column === column }?.width
                ?? column.windowNodes.lazy.compactMap { window -> CGFloat? in
                    guard !drawn.hidden.contains(window.token),
                          let previous = drawn.frames[window.token],
                          let landing = settled[window.token]
                    else { return nil }
                    return previous.width + target - landing.width
                }.first
            guard let start, abs(start - target) > 0.5 else { continue }
            column.cachedWidth = start
            column.animateWidthTo(
                newWidth: target,
                clock: animationClock,
                config: context.motion.scaled(windowMovementAnimationConfig),
                displayRefreshRate: displayRefreshRate(in: context.workspaceId),
                animated: context.motion.animationsEnabled
            )
        }
    }

    func animateRestoredWindows(
        from drawn: NiriDrawnLayout,
        start: [WindowToken: CGRect],
        context: NiriInteractionContext
    ) {
        for window in root(for: context.workspaceId)?.allWindows ?? []
            where !window.isHiddenInTabbedMode && !drawn.hidden.contains(window.token)
        {
            guard let previous = drawn.frames[window.token], let current = start[window.token] else { continue }
            animateLiveWindow(window, from: previous, to: current, context: context)
        }
    }

    func stopWindowMoveAnimations(in workspaceId: WorkspaceDescriptor.ID) {
        for window in root(for: workspaceId)?.allWindows ?? [] {
            window.stopMoveAnimations()
        }
    }
}
