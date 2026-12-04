// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// A screen as the product remembers it: its display UUID, which survives re-plugging, unlike `CGDirectDisplayID`.
/// A display that reports no UUID falls back to its name.
struct ScreenIdentity: Hashable, Sendable, CustomStringConvertible {
    let key: String

    init?(displayUUID: String?, name: String) {
        if let uuid = DisplayUUID.canonical(displayUUID) {
            key = uuid
        } else if !name.isEmpty {
            key = "name:\(name)"
        } else {
            return nil
        }
    }

    init?(monitor: Monitor) {
        self.init(displayUUID: monitor.displayUUID, name: monitor.name)
    }

    var description: String {
        key
    }
}

/// What a display change means for the strip.
enum ScreenChange: Equatable, Sendable {
    enum Arrival: Equatable, Sendable {
        /// The incoming screen has an arrangement: bring it back.
        case restore
        /// First use of the incoming screen: derive one from the outgoing screen's.
        case derive
    }

    /// No screen to tile (sleep, lid closed without an external display): save and restore nothing.
    case ignore
    /// Same screen, possibly a new resolution or scaling: keep the arrangement, re-check widths only.
    case revalidate
    case switchScreens(outgoing: ScreenIdentity, incoming: ScreenIdentity, arrival: Arrival)

    /// `sameDisplay`: the display before and after is the same physical display (same `CGDirectDisplayID`). Its
    /// identity can still read differently across a display event, when macOS reports no UUID for a moment and the
    /// identity falls back to the display's name; that is not a switch, and restoring the other identity's older
    /// arrangement would put back old widths, the desktop tile's included.
    static func decide(
        previous: ScreenIdentity?,
        current: ScreenIdentity?,
        known: Set<ScreenIdentity>,
        sameDisplay: Bool = false
    ) -> ScreenChange {
        guard let current else { return .ignore }
        guard let previous, previous != current, !sameDisplay else { return .revalidate }
        return .switchScreens(
            outgoing: previous,
            incoming: current,
            arrival: known.contains(current) ? .restore : .derive
        )
    }
}

/// One arrangement per screen, in memory only.
struct ScreenArrangementStore {
    private(set) var arrangements: [ScreenIdentity: NiriLayoutSnapshot] = [:]

    /// Screens with a remembered arrangement worth restoring. One holding no window, only the empty desktop tile,
    /// is not a known screen: restoring it would make every window count as new and undo tabs and stacks.
    var screens: Set<ScreenIdentity> {
        Set(arrangements.filter { !$0.value.columns.allSatisfy(\.windows.isEmpty) }.keys)
    }

    func arrangement(for screen: ScreenIdentity) -> NiriLayoutSnapshot? {
        arrangements[screen]
    }

    mutating func save(_ arrangement: NiriLayoutSnapshot, for screen: ScreenIdentity) {
        arrangements[screen] = arrangement.columns.isEmpty ? nil : arrangement
    }

    /// Forgets every screen whose arrangement holds windows but none that is still open. An arrangement holding
    /// no window at all (only the empty desktop tile) is kept: it still says where the tile goes and how wide.
    mutating func forgetScreens(holdingNoneOf open: Set<WindowToken>) {
        arrangements = arrangements.filter { _, arrangement in
            let windows = arrangement.columns.flatMap(\.windows)
            return windows.isEmpty || windows.contains(where: open.contains)
        }
    }
}

/// What Re-tile all needs to know to avoid stacking windows that cannot share a column: how tall a column is and the
/// least each window can be squeezed to along it.
struct RetileFit: Equatable {
    var minimums: [WindowToken: CGFloat]
    /// The column's extent along the stacking axis.
    var space: CGFloat
    var gap: CGFloat

    /// Whether windows with these minimums fit one above the other, with a gap between each and above and below.
    func fits(_ tokens: [WindowToken]) -> Bool {
        let sum = tokens.reduce(CGFloat(0)) { $0 + (minimums[$1] ?? 0) }
        return sum + gap * CGFloat(tokens.count + 1) <= space + 0.5
    }
}

/// The transformations an arrangement goes through when the screen changes. Pure: no engine, no windows.
enum ScreenArrangement {
    static func windows(of arrangement: NiriLayoutSnapshot) -> [WindowToken] {
        arrangement.columns.flatMap(\.windows)
    }

    /// The incoming screen's saved arrangement, brought up to date: closed windows dropped, new ones added,
    /// widths moved onto the screen's widths. Fits are pixel spans from the last time and are released.
    static func restored(
        _ saved: NiriLayoutSnapshot,
        current: NiriLayoutSnapshot,
        profile: ScreenProfile
    ) -> NiriLayoutSnapshot {
        let open = Set(windows(of: current))
        let kept = droppingClosedWindows(saved, keeping: open)
        let merged = mergingNewWindows(into: kept, from: current, profile: profile)
        return releasingFits(revalidatingWidths(merged, for: profile), focused: current.focused)
    }

    /// First use of a screen: column order kept, every column at the opening width, and stacked columns
    /// split into single rows, top to bottom becoming left to right, when the screen allows only 1 row.
    /// Tabbed columns stay tabbed. The desktop tile stays whole and in its place, its windows at the same places in
    /// it; it keeps its width when that is one of the screen's widths and takes the narrowest otherwise. A screen
    /// kind the user has shaped the tile on before (`rememberedTile`, from the runtime state) starts its tile
    /// that way instead, unless this run already holds an arrangement of the screen (`savedTile`).
    static func derived(
        from current: NiriLayoutSnapshot,
        for profile: ScreenProfile,
        savedTile: NiriLayoutSnapshot.Column? = nil,
        rememberedTile: DesktopTileMemory.Entry? = nil
    ) -> NiriLayoutSnapshot {
        var columns: [NiriLayoutSnapshot.Column] = []
        for column in current.columns {
            let sizing = column.isDesktopTile
                ? tileSizing(
                    from: (savedTile ?? column).sizing.sizing,
                    profile: profile,
                    remembered: savedTile == nil ? rememberedTile : nil
                )
                : openingSizing(from: column.sizing.sizing, profile: profile)
            if profile.rows == 1, column.displayMode == .normal, !column.isDesktopTile, column.windows.count > 1 {
                // Index 0 is the bottom of a column, so the top window comes last in `windows`.
                for (index, token) in column.windows.reversed().enumerated() {
                    columns.append(singleWindowColumn(
                        token,
                        id: index == 0 ? column.id : NodeId(),
                        sizing: sizing,
                        spans: column.sizing.windows[token]
                    ))
                }
            } else {
                columns.append(column.with(sizing: NiriColumnSizing(
                    sizing: sizing,
                    fittedWidth: nil,
                    fittedHeight: nil,
                    windows: column.sizing.windows
                )))
            }
        }
        return NiriLayoutSnapshot(
            columns: columns,
            manualWidthColumnCount: nil,
            manualHeightColumnCount: nil,
            focused: current.focused
        )
    }

    /// Re-tile all: every tiled window, in reading order (columns left to right, each top to bottom), dealt into
    /// columns of `profile.rows` windows at the opening width, the first of each pair on top. Tabs are undone, full
    /// width and fullscreen cleared and heights made equal. The desktop tile is left as it is, in its place; windows
    /// are not paired across it. A column keeps the id of the column its top window came from while that id is free,
    /// so columns that stay put are the same columns.
    /// Windows whose minimum heights (`fit`) cannot both fit in a column are not paired: each gets its own column.
    static func retiled(
        _ current: NiriLayoutSnapshot,
        for profile: ScreenProfile,
        fit: RetileFit? = nil
    ) -> NiriLayoutSnapshot {
        var columns: [NiriLayoutSnapshot.Column] = []
        var usedIds = Set(current.columns.filter(\.isDesktopTile).map(\.id))
        var run: [(token: WindowToken, source: NiriLayoutSnapshot.Column)] = []

        func dealRun() {
            var start = run.startIndex
            while start < run.endIndex {
                var end = start + 1
                while end < run.endIndex, end - start < max(profile.rows, 1),
                      fit?.fits(run[start ... end].map(\.token)) ?? true
                {
                    end += 1
                }
                let group = Array(run[start ..< end])
                start = end
                let id = group.lazy.map(\.source.id).first { !usedIds.contains($0) } ?? NodeId()
                usedIds.insert(id)
                // Index 0 is the bottom of a column, so the first window of the group goes last.
                let windows = group.map(\.token).reversed()
                let focusedIndex = current.focused.flatMap(Array(windows).firstIndex(of:))
                columns.append(NiriLayoutSnapshot.Column(
                    id: id,
                    windows: Array(windows),
                    sizing: NiriColumnSizing(
                        sizing: openingSizing(from: group[0].source.sizing.sizing, profile: profile),
                        fittedWidth: nil,
                        fittedHeight: nil,
                        windows: Dictionary(uniqueKeysWithValues: group.map { token, source in
                            let spans = source.sizing.windows[token]
                            return (token, NiriWindowSpans(
                                height: .default,
                                windowWidth: spans?.windowWidth ?? .default,
                                savedHeight: nil,
                                sizingMode: .normal
                            ))
                        })
                    ),
                    displayMode: .normal,
                    activeTile: focusedIndex ?? 0
                ))
            }
            run.removeAll()
        }

        for column in current.columns {
            if column.isDesktopTile {
                dealRun()
                columns.append(column)
            } else {
                run += column.windows.reversed().map { ($0, column) }
            }
        }
        dealRun()
        return NiriLayoutSnapshot(
            columns: columns,
            manualWidthColumnCount: nil,
            manualHeightColumnCount: nil,
            focused: current.focused
        )
    }

    /// Windows not in `open` are dropped; a column left empty disappears, except the desktop tile.
    static func droppingClosedWindows(
        _ arrangement: NiriLayoutSnapshot,
        keeping open: Set<WindowToken>
    ) -> NiriLayoutSnapshot {
        let columns = arrangement.columns.compactMap { column -> NiriLayoutSnapshot.Column? in
            let kept = column.windows.filter(open.contains)
            if kept.isEmpty, column.isDesktopTile {
                return column.with(
                    windows: [],
                    sizing: NiriColumnSizing(
                        sizing: column.sizing.sizing,
                        fittedWidth: column.sizing.fittedWidth,
                        fittedHeight: column.sizing.fittedHeight,
                        windows: [:]
                    ),
                    activeTile: 0
                )
            }
            guard !kept.isEmpty else { return nil }
            guard kept.count != column.windows.count else { return column }
            let active = column.windows.indices.contains(column.activeTile) ? column.windows[column.activeTile] : nil
            let activeTile = active.flatMap(kept.firstIndex(of:)) ?? min(max(column.activeTile, 0), kept.count - 1)
            return column.with(
                windows: kept,
                sizing: NiriColumnSizing(
                    sizing: column.sizing.sizing,
                    fittedWidth: column.sizing.fittedWidth,
                    fittedHeight: column.sizing.fittedHeight,
                    windows: column.sizing.windows.filter { open.contains($0.key) }
                ),
                activeTile: activeTile
            )
        }
        return NiriLayoutSnapshot(
            columns: columns,
            manualWidthColumnCount: arrangement.manualWidthColumnCount,
            manualHeightColumnCount: arrangement.manualHeightColumnCount,
            focused: arrangement.focused.flatMap { open.contains($0) ? $0 : nil }
        )
    }

    /// Every window in `current` that `arrangement` does not hold becomes its own column at the opening width,
    /// right after the column of the window before it in `current`; failing that, before the column of the
    /// window after it; failing that, at the end. A floating window joins the arrangement's desktop tile, centred
    /// at its size; when the arrangement has no tile, one opens at the opening width where that column would go.
    static func mergingNewWindows(
        into arrangement: NiriLayoutSnapshot,
        from current: NiriLayoutSnapshot,
        profile: ScreenProfile
    ) -> NiriLayoutSnapshot {
        var placed = Set(windows(of: arrangement))
        let order = windows(of: current)
        guard order.contains(where: { !placed.contains($0) }) else { return arrangement }
        let known = placed
        var columns = arrangement.columns
        func columnIndex(holding token: WindowToken) -> Int? {
            columns.firstIndex { $0.windows.contains(token) }
        }
        for (position, token) in order.enumerated() where !placed.contains(token) {
            guard let source = current.columns.first(where: { $0.windows.contains(token) }) else { continue }
            if source.isDesktopTile, let tileIndex = columns.firstIndex(where: \.isDesktopTile) {
                let tile = columns[tileIndex]
                var arrivals = tile.tileArrivalSizes
                arrivals[token] = source.tileFrames[token]?.size
                columns[tileIndex] = tile.with(windows: tile.windows + [token], tileArrivalSizes: arrivals)
                placed.insert(token)
                continue
            }
            let column = source.isDesktopTile
                ? NiriLayoutSnapshot.Column(
                    id: source.id,
                    windows: [token],
                    sizing: NiriColumnSizing(
                        sizing: openingSizing(from: source.sizing.sizing, profile: profile),
                        fittedWidth: nil,
                        fittedHeight: nil,
                        windows: [:]
                    ),
                    displayMode: .normal,
                    activeTile: 0,
                    isDesktopTile: true,
                    tileArrivalSizes: source.tileFrames[token].map { [token: $0.size] } ?? [:]
                )
                : singleWindowColumn(
                    token,
                    id: NodeId(),
                    sizing: openingSizing(from: source.sizing.sizing, profile: profile),
                    spans: source.sizing.windows[token]
                )
            if let before = order[..<position].last(where: placed.contains), let index = columnIndex(holding: before) {
                columns.insert(column, at: index + 1)
            } else if let after = order[(position + 1)...].first(where: known.contains),
                      let index = columnIndex(holding: after)
            {
                columns.insert(column, at: index)
            } else {
                columns.append(column)
            }
            placed.insert(token)
        }
        return NiriLayoutSnapshot(
            columns: columns,
            manualWidthColumnCount: arrangement.manualWidthColumnCount,
            manualHeightColumnCount: arrangement.manualHeightColumnCount,
            focused: arrangement.focused
        )
    }

    /// Whether any column's width is not one of the screen's widths.
    static func needsWidthRevalidation(_ arrangement: NiriLayoutSnapshot, for profile: ScreenProfile) -> Bool {
        arrangement.columns.contains { column in
            let sizing = column.sizing.sizing
            return revalidated(sizing.width, for: profile) != sizing.width
                || sizing.savedWidth.map { revalidated($0, for: profile) != $0 } == true
        }
    }

    /// Every width that is not one of the screen's widths moves to the nearest one.
    static func revalidatingWidths(_ arrangement: NiriLayoutSnapshot, for profile: ScreenProfile) -> NiriLayoutSnapshot {
        NiriLayoutSnapshot(
            columns: arrangement.columns.map { column in
                let sizing = column.sizing.sizing
                let width = revalidated(sizing.width, for: profile)
                return column.with(
                    sizing: NiriColumnSizing(
                        sizing: NiriContainerSizingState(
                            width: width,
                            presetWidthIndex: width.isProportion ? profile.index(of: Double(width.value)) : nil,
                            isFullWidth: sizing.isFullWidth,
                            savedWidth: sizing.savedWidth.map { revalidated($0, for: profile) },
                            hasManualSingleWindowWidthOverride: sizing.hasManualSingleWindowWidthOverride,
                            height: sizing.height,
                            isFullHeight: sizing.isFullHeight,
                            savedHeight: sizing.savedHeight,
                            hasManualSingleWindowHeightOverride: sizing.hasManualSingleWindowHeightOverride
                        ),
                        fittedWidth: column.sizing.fittedWidth,
                        fittedHeight: column.sizing.fittedHeight,
                        windows: column.sizing.windows
                    )
                )
            },
            manualWidthColumnCount: arrangement.manualWidthColumnCount,
            manualHeightColumnCount: arrangement.manualHeightColumnCount,
            focused: arrangement.focused
        )
    }

    private static func revalidated(_ width: ProportionalSize, for profile: ScreenProfile) -> ProportionalSize {
        guard case let .proportion(share) = width, profile.index(of: Double(share)) == nil else { return width }
        return .proportion(CGFloat(profile.nearestWidth(to: Double(share)).value))
    }

    private static func releasingFits(_ arrangement: NiriLayoutSnapshot, focused: WindowToken?) -> NiriLayoutSnapshot {
        NiriLayoutSnapshot(
            columns: arrangement.columns.map { column in
                column.with(sizing: NiriColumnSizing(
                    sizing: column.sizing.sizing,
                    fittedWidth: nil,
                    fittedHeight: nil,
                    windows: column.sizing.windows
                ))
            },
            manualWidthColumnCount: nil,
            manualHeightColumnCount: nil,
            focused: focused
        )
    }

    private static func openingSizing(
        from base: NiriContainerSizingState,
        profile: ScreenProfile
    ) -> NiriContainerSizingState {
        NiriContainerSizingState(
            width: .proportion(CGFloat(profile.openingWidth.value)),
            presetWidthIndex: profile.widths.firstIndex(of: profile.openingWidth),
            isFullWidth: false,
            savedWidth: nil,
            hasManualSingleWindowWidthOverride: false,
            height: base.height,
            isFullHeight: base.isFullHeight,
            savedHeight: base.savedHeight,
            hasManualSingleWindowHeightOverride: base.hasManualSingleWindowHeightOverride
        )
    }

    /// The desktop tile's sizing on a screen used for the first time: its width kept when the screen offers it,
    /// otherwise the screen's narrowest width. Full width is kept.
    private static func tileSizing(
        from base: NiriContainerSizingState,
        profile: ScreenProfile,
        remembered: DesktopTileMemory.Entry? = nil
    ) -> NiriContainerSizingState {
        if let remembered {
            var memory = DesktopTileMemory()
            memory[profile.kind] = remembered
            let start = memory.start(for: profile)
            let share = ProportionalSize.proportion(CGFloat(start.width.value))
            return NiriContainerSizingState(
                width: share,
                presetWidthIndex: start.isFullWidth ? nil : profile.index(of: start.width.value),
                isFullWidth: start.isFullWidth,
                savedWidth: start.isFullWidth ? share : nil,
                hasManualSingleWindowWidthOverride: start.isFullWidth,
                height: base.height,
                isFullHeight: base.isFullHeight,
                savedHeight: base.savedHeight,
                hasManualSingleWindowHeightOverride: base.hasManualSingleWindowHeightOverride
            )
        }
        let width: ProportionalSize = if case let .proportion(share) = base.width, profile.index(of: Double(share)) != nil {
            base.width
        } else {
            .proportion(CGFloat((profile.widths.first ?? profile.openingWidth).value))
        }
        return NiriContainerSizingState(
            width: width,
            presetWidthIndex: width.isProportion ? profile.index(of: Double(width.value)) : nil,
            isFullWidth: base.isFullWidth,
            savedWidth: base.savedWidth.flatMap { saved in
                if case let .proportion(share) = saved, profile.index(of: Double(share)) == nil { return nil }
                return saved
            },
            hasManualSingleWindowWidthOverride: false,
            height: base.height,
            isFullHeight: base.isFullHeight,
            savedHeight: base.savedHeight,
            hasManualSingleWindowHeightOverride: base.hasManualSingleWindowHeightOverride
        )
    }

    /// A column of one window; the window's row height goes back to the default since it has the column to itself.
    private static func singleWindowColumn(
        _ token: WindowToken,
        id: NodeId,
        sizing: NiriContainerSizingState,
        spans: NiriWindowSpans?
    ) -> NiriLayoutSnapshot.Column {
        let alone = spans.map {
            NiriWindowSpans(height: .default, windowWidth: $0.windowWidth, savedHeight: nil, sizingMode: $0.sizingMode)
        }
        return NiriLayoutSnapshot.Column(
            id: id,
            windows: [token],
            sizing: NiriColumnSizing(
                sizing: sizing,
                fittedWidth: nil,
                fittedHeight: nil,
                windows: alone.map { [token: $0] } ?? [:]
            ),
            displayMode: .normal,
            activeTile: 0
        )
    }
}

extension NiriLayoutSnapshot.Column {
    /// This column with some parts replaced; the desktop tile and the places of the windows it keeps carry over.
    func with(
        windows: [WindowToken]? = nil,
        sizing: NiriColumnSizing? = nil,
        activeTile: Int? = nil,
        tileFrames: [WindowToken: CGRect]? = nil,
        tileArrivalSizes: [WindowToken: CGSize]? = nil
    ) -> NiriLayoutSnapshot.Column {
        let windows = windows ?? self.windows
        let kept = Set(windows)
        return NiriLayoutSnapshot.Column(
            id: id,
            windows: windows,
            sizing: sizing ?? self.sizing,
            displayMode: displayMode,
            activeTile: activeTile ?? self.activeTile,
            isDesktopTile: isDesktopTile,
            tileFrames: (tileFrames ?? self.tileFrames).filter { kept.contains($0.key) },
            tileArrivalSizes: (tileArrivalSizes ?? self.tileArrivalSizes).filter { kept.contains($0.key) }
        )
    }
}

extension NiriWindowSpans {
    init(height: WeightedSize, windowWidth: WeightedSize, savedHeight: WeightedSize?, sizingMode: SizingMode) {
        self.height = height
        self.windowWidth = windowWidth
        self.savedHeight = savedHeight
        self.sizingMode = sizingMode
    }
}

extension NiriColumnSizing {
    init(
        sizing: NiriContainerSizingState,
        fittedWidth: CGFloat?,
        fittedHeight: CGFloat?,
        windows: [WindowToken: NiriWindowSpans]
    ) {
        self.sizing = sizing
        self.fittedWidth = fittedWidth
        self.fittedHeight = fittedHeight
        self.windows = windows
    }
}
