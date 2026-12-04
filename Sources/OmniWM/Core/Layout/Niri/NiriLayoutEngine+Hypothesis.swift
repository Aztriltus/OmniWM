// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// A what-if on one workspace's strip: run a real engine operation, read what it produced, and put every node back
/// exactly as it was, the same objects in the same places with the same values. Overview uses it to show the outcome
/// of a drop before the drop, solved by the same code that will commit it.
extension NiriLayoutEngine {
    private struct ColumnMemento {
        let column: NiriContainer
        let children: [NiriNode]
        let size: CGFloat
        let displayMode: ColumnDisplay
        let isDesktopTile: Bool
        let activeTileIdx: Int
        let width: ProportionalSize
        let cachedWidth: CGFloat
        let presetWidthIdx: Int?
        let isFullWidth: Bool
        let savedWidth: ProportionalSize?
        let hasManualSingleWindowWidthOverride: Bool
        let height: ProportionalSize
        let cachedHeight: CGFloat
        let isFullHeight: Bool
        let savedHeight: ProportionalSize?
        let hasManualSingleWindowHeightOverride: Bool
        let moveAnimation: MoveAnimation?
        let widthAnimation: SpringAnimation?
        let targetWidth: CGFloat?
        let heightAnimation: SpringAnimation?
        let targetHeight: CGFloat?
        let fittedWidth: CGFloat?
        let fittedHeight: CGFloat?

        init(_ column: NiriContainer) {
            self.column = column
            children = column.children
            size = column.size
            displayMode = column.displayMode
            isDesktopTile = column.isDesktopTile
            activeTileIdx = column.activeTileIdx
            width = column.width
            cachedWidth = column.cachedWidth
            presetWidthIdx = column.presetWidthIdx
            isFullWidth = column.isFullWidth
            savedWidth = column.savedWidth
            hasManualSingleWindowWidthOverride = column.hasManualSingleWindowWidthOverride
            height = column.height
            cachedHeight = column.cachedHeight
            isFullHeight = column.isFullHeight
            savedHeight = column.savedHeight
            hasManualSingleWindowHeightOverride = column.hasManualSingleWindowHeightOverride
            moveAnimation = column.moveAnimation
            widthAnimation = column.widthAnimation
            targetWidth = column.targetWidth
            heightAnimation = column.heightAnimation
            targetHeight = column.targetHeight
            fittedWidth = column.fittedWidth
            fittedHeight = column.fittedHeight
        }

        func restoreValues() {
            column.size = size
            column.displayMode = displayMode
            column.isDesktopTile = isDesktopTile
            column.width = width
            column.cachedWidth = cachedWidth
            column.presetWidthIdx = presetWidthIdx
            column.isFullWidth = isFullWidth
            column.savedWidth = savedWidth
            column.hasManualSingleWindowWidthOverride = hasManualSingleWindowWidthOverride
            column.height = height
            column.cachedHeight = cachedHeight
            column.isFullHeight = isFullHeight
            column.savedHeight = savedHeight
            column.hasManualSingleWindowHeightOverride = hasManualSingleWindowHeightOverride
            column.moveAnimation = moveAnimation
            column.widthAnimation = widthAnimation
            column.targetWidth = targetWidth
            column.heightAnimation = heightAnimation
            column.targetHeight = targetHeight
            column.fittedWidth = fittedWidth
            column.fittedHeight = fittedHeight
            column.setActiveTileIdx(activeTileIdx)
        }
    }

    private struct WindowMemento {
        let window: NiriWindow
        let size: CGFloat
        let height: WeightedSize
        let windowWidth: WeightedSize
        let savedHeight: WeightedSize?
        let sizingMode: SizingMode
        let isHiddenInTabbedMode: Bool
        let tileFrame: CGRect?
        let tileArrivalSize: CGSize?
        let tileArrivalOrigin: CGPoint?
        let moveXAnimation: MoveAnimation?
        let moveYAnimation: MoveAnimation?
        let resolvedHeight: CGFloat?
        let resolvedWidth: CGFloat?
        let heightFixedByConstraint: Bool
        let widthFixedByConstraint: Bool

        init(_ window: NiriWindow) {
            self.window = window
            size = window.size
            height = window.height
            windowWidth = window.windowWidth
            savedHeight = window.savedHeight
            sizingMode = window.sizingMode
            isHiddenInTabbedMode = window.isHiddenInTabbedMode
            tileFrame = window.tileFrame
            tileArrivalSize = window.tileArrivalSize
            tileArrivalOrigin = window.tileArrivalOrigin
            moveXAnimation = window.moveXAnimation
            moveYAnimation = window.moveYAnimation
            resolvedHeight = window.resolvedHeight
            resolvedWidth = window.resolvedWidth
            heightFixedByConstraint = window.heightFixedByConstraint
            widthFixedByConstraint = window.widthFixedByConstraint
        }

        func restoreValues() {
            window.size = size
            if window.height != height { window.height = height }
            if window.windowWidth != windowWidth { window.windowWidth = windowWidth }
            window.savedHeight = savedHeight
            window.sizingMode = sizingMode
            window.isHiddenInTabbedMode = isHiddenInTabbedMode
            window.tileFrame = tileFrame
            window.tileArrivalSize = tileArrivalSize
            window.tileArrivalOrigin = tileArrivalOrigin
            window.moveXAnimation = moveXAnimation
            window.moveYAnimation = moveYAnimation
            window.resolvedHeight = resolvedHeight
            window.resolvedWidth = resolvedWidth
            window.heightFixedByConstraint = heightFixedByConstraint
            window.widthFixedByConstraint = widthFixedByConstraint
        }
    }

    private struct WorkspaceMemento {
        let rootChildren: [NiriNode]
        let columns: [ColumnMemento]
        let windows: [WindowMemento]
        let manualWidthColumnCount: Int?
        let manualHeightColumnCount: Int?
        let shrinkToFitColumnIds: Set<NodeId>
        let autoFitRequested: Bool
    }

    /// Runs `body` against this workspace and then restores it. Only for operations that rearrange existing windows
    /// and columns (insert, stack, move into or out of the desktop tile); it never adds or removes a window.
    func withHypothesis<T>(in workspaceId: WorkspaceDescriptor.ID, _ body: () -> T) -> T {
        assertSanctionedMutation()
        guard let memento = captureHypothesisMemento(in: workspaceId) else { return body() }
        let result = body()
        restoreHypothesisMemento(memento, in: workspaceId)
        return result
    }

    private func captureHypothesisMemento(in workspaceId: WorkspaceDescriptor.ID) -> WorkspaceMemento? {
        guard let root = root(for: workspaceId) else { return nil }
        let state = ensureState(for: workspaceId)
        let columns = root.columns
        return WorkspaceMemento(
            rootChildren: root.children,
            columns: columns.map(ColumnMemento.init),
            windows: columns.flatMap(\.windowNodes).map(WindowMemento.init),
            manualWidthColumnCount: state.manualWidthColumnCount,
            manualHeightColumnCount: state.manualHeightColumnCount,
            shrinkToFitColumnIds: state.shrinkToFitColumnIds,
            autoFitRequested: state.autoFitRequested
        )
    }

    private func restoreHypothesisMemento(_ memento: WorkspaceMemento, in workspaceId: WorkspaceDescriptor.ID) {
        guard let root = root(for: workspaceId) else { return }
        // Windows back into their own columns first (a column may be detached from the strip at this point), then the
        // columns back into the strip in their order, then anything the operation created is dropped.
        for column in memento.columns {
            for (index, child) in column.children.enumerated()
                where child.parent !== column.column || column.column.children.indices.contains(index) == false
                || column.column.children[index] !== child
            {
                column.column.insertChild(child, at: index)
            }
        }
        for (index, child) in memento.rootChildren.enumerated()
            where root.children.indices.contains(index) == false || root.children[index] !== child
        {
            root.insertChild(child, at: index)
        }
        let kept = Set(memento.rootChildren.map(ObjectIdentifier.init))
        for extra in root.children where !kept.contains(ObjectIdentifier(extra)) {
            extra.remove()
        }
        for column in memento.columns {
            let wanted = Set(column.children.map(ObjectIdentifier.init))
            for stray in column.column.children where !wanted.contains(ObjectIdentifier(stray)) {
                stray.detach()
            }
            column.restoreValues()
        }
        for window in memento.windows { window.restoreValues() }
        let state = ensureState(for: workspaceId)
        state.manualWidthColumnCount = memento.manualWidthColumnCount
        state.manualHeightColumnCount = memento.manualHeightColumnCount
        state.shrinkToFitColumnIds = memento.shrinkToFitColumnIds
        state.autoFitRequested = memento.autoFitRequested
    }
}
