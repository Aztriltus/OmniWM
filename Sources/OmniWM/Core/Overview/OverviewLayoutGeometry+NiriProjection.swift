// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension OverviewLayoutGeometry {
    struct NiriWorkspaceProjection {
        let section: OverviewWorkspaceSection
        let columns: [OverviewNiriColumn]
    }

    /// The whole strip fitted into the screen (`OverviewFitLayout`): every column in view, in order, wrapping onto
    /// more lines as the strip grows. Nothing scrolls.
    func buildNiriWorkspaceProjection(
        workspace: OverviewWorkspaceLayoutItem,
        snapshot: NiriOverviewWorkspaceSnapshot,
        windows: [(WindowHandle, OverviewWindowLayoutData)],
        searchQuery: String,
        currentY: inout CGFloat
    ) -> NiriWorkspaceProjection? {
        guard !snapshot.columns.isEmpty else { return nil }
        let area = fitArea
        let placement = OverviewFitLayout.place(snapshot, in: area)
        let fit = placement.fit
        let windowsByToken = Dictionary(windows.map { ($0.1.token, $0) }, uniquingKeysWith: { first, _ in first })
        var items: [OverviewWindowItem] = []
        var columns: [OverviewNiriColumn] = []
        var tiledTokens: Set<WindowToken> = []
        for (position, placed) in placement.columns.enumerated() {
            let column = snapshot.columns[placed.snapshotIndex]
            let members = makeNiriColumnItems(
                column,
                windowsByToken: windowsByToken,
                frames: placement.tiles,
                scale: fit.scale,
                searchQuery: searchQuery
            )
            items.append(contentsOf: members)
            tiledTokens.formUnion(column.tiles.map(\.token))
            // The desktop tile is a column even when no window floats in it: a place to drop one.
            if !members.isEmpty || column.isDesktopTile {
                columns.append(OverviewNiriColumn(
                    workspaceId: workspace.id,
                    columnIndex: column.index,
                    frame: placed.slot,
                    windowHandles: members.map(\.handle),
                    isTabbed: column.isTabbed,
                    isDesktopTile: column.isDesktopTile,
                    line: fit.line(of: position) ?? 0
                ))
            }
        }
        items.append(contentsOf: makeFloatingItems(
            windows.filter { !tiledTokens.contains($0.1.token) },
            area: area,
            scale: fit.scale,
            searchQuery: searchQuery
        ))
        var section = OverviewWorkspaceSection(
            workspaceId: workspace.id,
            name: workspace.name,
            windows: items,
            sectionFrame: screenFrame,
            labelFrame: .zero,
            gridFrame: area,
            isActive: workspace.isActive,
            displayId: workspace.displayId,
            viewportFrame: monitorLocalFrame,
            visibleFrame: area,
            ribbonFrame: area
        )
        section.orientation = snapshot.strip?.orientation ?? .horizontal
        section.lineFrames = fit.lineFrames
        currentY = area.minY - scaledWorkspaceSectionPadding
        return NiriWorkspaceProjection(section: section, columns: columns)
    }

    /// Where cards may go: the screen less margins, below the search field and any notch.
    var fitArea: CGRect {
        OverviewFitLayout.area(in: screenFrame, topInset: screenFrame.maxY - searchBarFrame.maxY - 20)
    }

    /// Windows outside the strip (short-lived panels) keep their place on screen, shrunk by the strip's scale about
    /// the middle of the screen.
    private func makeFloatingItems(
        _ windows: [(WindowHandle, OverviewWindowLayoutData)],
        area: CGRect,
        scale: CGFloat,
        searchQuery: String
    ) -> [OverviewWindowItem] {
        let scale = scale > 0 ? scale : OverviewFitLayout.maximumScale
        return windows.map { handle, data in
            let frame = normalizedSourceFrame(data.floatingPreviewFrame ?? data.frame)
            var item = makeWindowItem(
                handle: handle,
                workspaceId: data.workspaceId,
                windowData: data,
                overviewFrame: CGRect(
                    x: area.midX + (frame.minX - screenFrame.midX) * scale,
                    y: area.midY + (frame.minY - screenFrame.midY) * scale,
                    width: max(1, frame.width * scale),
                    height: max(1, frame.height * scale)
                ),
                searchQuery: searchQuery
            )
            item.contentScale = scale
            return item
        }
    }

    private func makeNiriColumnItems(
        _ column: NiriOverviewColumnSnapshot,
        windowsByToken: [WindowToken: (WindowHandle, OverviewWindowLayoutData)],
        frames: [WindowToken: CGRect],
        scale: CGFloat,
        searchQuery: String
    ) -> [OverviewWindowItem] {
        let members = column.tiles.compactMap { tile -> OverviewWindowItem? in
            guard let (handle, data) = windowsByToken[tile.token], let frame = frames[tile.token] else { return nil }
            var item = makeWindowItem(
                handle: handle, workspaceId: data.workspaceId, windowData: data,
                overviewFrame: frame,
                searchQuery: searchQuery
            )
            item.isTiled = true
            item.isViewportAnchored = tile.isViewportAnchored
            item.contentScale = scale
            return item
        }
        let displayed = members.first { !searchQuery.isEmpty && $0.matchesSearch }?.handle
            ?? column.activeToken.flatMap { windowsByToken[$0]?.0 } ?? members.first?.handle
        return members.map {
            var item = $0
            item.isDisplayed = !column.isTabbed || item.handle == displayed
            return item
        }
    }
}
