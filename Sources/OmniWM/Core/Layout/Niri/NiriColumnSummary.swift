// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

enum NiriColumnViewportRelation: Equatable {
    case before
    case intersecting
    case after
}

struct NiriViewportScratch {
    fileprivate(set) var relations: [NiriColumnViewportRelation] = []
    fileprivate var spans: [CGFloat] = []
    fileprivate var positions: [CGFloat] = []
    fileprivate var placementMonitors: [HiddenPlacementMonitorContext] = []
    fileprivate var placementMonitorsCollected = false

}

private struct NiriViewportWindow {
    let frame: CGRect
    let orientation: Monitor.Orientation
    let viewStart: CGFloat
    let contentInset: CGFloat
    let tolerance: CGFloat
    let placementMonitor: HiddenPlacementMonitorContext?

    func relation(
        start position: CGFloat, span: CGFloat, parks: Bool, monitors: [HiddenPlacementMonitorContext]
    ) -> NiriColumnViewportRelation {
        let isHorizontal = orientation == .horizontal
        let start = position - viewStart
        let inset = (parks ? contentInset : 0) + tolerance
        if start + span <= inset { return .before }
        if start >= (isHorizontal ? frame.width : frame.height) - inset { return .after }
        let rect = isHorizontal
            ? CGRect(x: frame.minX + start, y: frame.minY, width: span, height: frame.height)
            : CGRect(x: frame.minX, y: frame.minY + start, width: frame.width, height: span)
        switch NiriMonitorPlaneGeometry.overflowEdgeIntersectingNeighboringMonitor(
            rect,
            viewportFrame: frame,
            orientation: orientation,
            hiddenPlacementMonitor: placementMonitor,
            hiddenPlacementMonitors: monitors
        ) {
        case .minimum: return .before
        case .maximum: return .after
        case nil: return .intersecting
        }
    }
}

extension NiriLayoutEngine {

    func viewportRelations(
        of columns: [NiriProjectedColumn],
        in workspaceId: WorkspaceDescriptor.ID,
        state: ViewportState,
        geometry: NiriSizingGeometry
    ) -> [NiriColumnViewportRelation] {
        var scratch = NiriViewportScratch()
        viewportRelations(of: columns, in: workspaceId, state: state, geometry: geometry, into: &scratch)
        return scratch.relations
    }

    func viewportRelations(
        of columns: [NiriProjectedColumn],
        in workspaceId: WorkspaceDescriptor.ID,
        state: ViewportState,
        geometry: NiriSizingGeometry,
        into scratch: inout NiriViewportScratch
    ) {
        scratch.relations.removeAll(keepingCapacity: true)
        guard !columns.isEmpty else { return }
        let projected = columns.span
        measure(projected, geometry: geometry, into: &scratch)
        if !scratch.placementMonitorsCollected {
            scratch.placementMonitors.removeAll(keepingCapacity: true)
            scratch.placementMonitors.reserveCapacity(monitors.count)
            for monitor in monitors.values {
                scratch.placementMonitors.append(HiddenPlacementMonitorContext(monitor))
            }
            scratch.placementMonitorsCollected = true
        }
        let activeIndex = projectedActiveColumnIndex(state: state, columns: columns, in: workspaceId)
        let frame = geometry.workingFrame
        let viewport = NiriViewportWindow(
            frame: frame,
            orientation: geometry.orientation,
            viewStart: scratch.positions[activeIndex] + state.viewOffset,
            contentInset: settledContentInset(
                viewportSpan: geometry.orientation == .horizontal ? frame.width : frame.height,
                activeSpan: scratch.spans[activeIndex],
                gap: geometry.gaps
            ),
            tolerance: 0.5 / max(displayScale(in: workspaceId), 1),
            placementMonitor: monitorForWorkspace(workspaceId).map(HiddenPlacementMonitorContext.init)
        )
        scratch.relations.reserveCapacity(projected.count)
        for index in projected.indices {
            let windowsCopy = projected[index].windows
            let relation = index == activeIndex ? .intersecting : viewport.relation(
                start: scratch.positions[index], span: scratch.spans[index],
                parks: Self.parksOutsideContent(windowsCopy.span, selected: state.selectedNodeId),
                monitors: scratch.placementMonitors
            )
            scratch.relations.append(relation)
        }
    }

    private func measure(
        _ projected: Span<NiriProjectedColumn>, geometry: NiriSizingGeometry, into scratch: inout NiriViewportScratch
    ) {
        scratch.spans.removeAll(keepingCapacity: true)
        scratch.positions.removeAll(keepingCapacity: true)
        scratch.spans.reserveCapacity(projected.count)
        scratch.positions.reserveCapacity(projected.count)
        var position: CGFloat = 0
        for index in projected.indices {
            let span = settledPrimarySpan(of: projected[index], geometry: geometry)
            scratch.spans.append(span)
            scratch.positions.append(position)
            position += span + geometry.gaps
        }
    }

    static func parksOutsideContent(_ windows: Span<NiriWindow>, selected: NodeId?) -> Bool {
        for offset in windows.indices {
            if windows[offset].sizingMode != .normal { return false }
            if windows[offset].id == selected { return false }
        }
        return true
    }

    private func settledPrimarySpan(of column: borrowing NiriProjectedColumn, geometry: NiriSizingGeometry) -> CGFloat {
        settledPrimarySpan(of: column.column, windows: column.windows.span, geometry: geometry)
    }

    func settledPrimarySpan(
        of column: borrowing NiriContainer, windows: borrowing Span<NiriWindow>, geometry: NiriSizingGeometry,
        fullMembership: Bool? = nil
    ) -> CGFloat {
        let cachedSpan = projectedPrimarySpan(
            of: column, windows: windows, geometry: geometry, fullMembership: fullMembership
        )
        let span = cachedSpan > 0 ? cachedSpan : rawProjectedPrimarySpan(
            of: column,
            windows: windows,
            geometry: geometry
        )
        return switch geometry.orientation {
        case .horizontal: column.targetWidth ?? span
        case .vertical: column.targetHeight ?? span
        }
    }
}

struct NiriResolvedScrollStrip {
    struct Column {
        let position: CGFloat
        let span: CGFloat
    }

    let columns: [Column]
    let activeIndex: Int
    let activeMode: SizingMode
}

extension NiriLayoutEngine {
}
