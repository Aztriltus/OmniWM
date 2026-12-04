// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

enum OverviewState {
    case closed
    case opening
    case open
    case closing(targetWindow: WindowHandle?)

    var isOpen: Bool {
        switch self {
        case .open,
             .opening,
             .closing:
            return true
        case .closed:
            return false
        }
    }

    var isAnimating: Bool {
        switch self {
        case .opening,
             .closing:
            return true
        case .open,
             .closed:
            return false
        }
    }

    var isClosing: Bool {
        if case .closing = self { return true }
        return false
    }

    var gestureAction: OverviewGestureAction {
        switch self {
        case .closed:
            .open
        case .open:
            .close
        case .opening,
             .closing:
            .resume
        }
    }
}

struct OverviewWorkspaceSection {
    let workspaceId: WorkspaceDescriptor.ID
    let name: String
    var windows: [OverviewWindowItem]
    var sectionFrame: CGRect
    var labelFrame: CGRect
    var gridFrame: CGRect
    var isActive: Bool
    var displayId: CGDirectDisplayID?
    var viewportFrame: CGRect = .zero
    var visibleFrame: CGRect = .zero
    var ribbonFrame: CGRect = .zero
    var orientation: Monitor.Orientation = .horizontal
    /// The band of each line of the fitted strip, top line first.
    var lineFrames: [CGRect] = []

    var isEmpty: Bool {
        windows.isEmpty
    }

    var contentScale: CGFloat {
        viewportFrame.width > 0 ? visibleFrame.width / viewportFrame.width : 1
    }
}

struct OverviewWindowItem {
    let handle: WindowHandle
    let windowId: Int
    let workspaceId: WorkspaceDescriptor.ID
    let title: String
    let appName: String
    let appIcon: CGImage?
    let originalFrame: CGRect
    var overviewFrame: CGRect
    let matchesSearch: Bool
    var restFrame: CGRect?
    var isNativeFullscreen = false
    var contentScale: CGFloat = 1
    var isTiled = false
    var isViewportAnchored = false
    var isDisplayed = true

    var closeButtonFrame: CGRect {
        let size: CGFloat = 20
        let padding: CGFloat = 6
        return CGRect(
            x: overviewFrame.maxX - size - padding,
            y: overviewFrame.maxY - size - padding,
            width: size,
            height: size
        )
    }

    func interpolatedFrame(progress: Double) -> CGRect {
        let fraction = CGFloat(progress)
        let from = restFrame ?? originalFrame
        return CGRect(
            x: from.origin.x + (overviewFrame.origin.x - from.origin.x) * fraction,
            y: from.origin.y + (overviewFrame.origin.y - from.origin.y) * fraction,
            width: from.width + (overviewFrame.width - from.width) * fraction,
            height: from.height + (overviewFrame.height - from.height) * fraction
        )
    }
}

struct OverviewLayout {
    struct WindowHit {
        let window: OverviewWindowItem
        let isCloseButton: Bool
    }

    private struct WindowPosition {
        let sectionIndex: Int
        let windowIndex: Int
    }

    private(set) var workspaceSections: [OverviewWorkspaceSection]
    private(set) var anchorWorkspaceId: WorkspaceDescriptor.ID?

    var searchBarFrame: CGRect
    var viewportFrame: CGRect
    var totalContentHeight: CGFloat
    var scrollOffset: CGFloat
    var scale: CGFloat
    var niriColumnsByWorkspace: [WorkspaceDescriptor.ID: [OverviewNiriColumn]]
    /// While a drag is under way: the empty slot where the dragged item will land.
    var dragSlot: OverviewDragSlot?
    private var windowPositionByHandle: [WindowHandle: WindowPosition]

    init() {
        workspaceSections = []
        searchBarFrame = .zero
        viewportFrame = .zero
        totalContentHeight = 0
        scrollOffset = 0
        scale = 1.0
        niriColumnsByWorkspace = [:]
        windowPositionByHandle = [:]
    }

    var allWindows: [OverviewWindowItem] {
        workspaceSections.flatMap(\.windows)
    }

    mutating func replaceWorkspaceSections(_ sections: [OverviewWorkspaceSection]) {
        workspaceSections = sections
        rebuildWindowIndex()
    }

    mutating func settleRestFrames(anchorWorkspaceId: WorkspaceDescriptor.ID?) {
        self.anchorWorkspaceId = anchorWorkspaceId
        let anchor = workspaceSections
            .first { $0.workspaceId == anchorWorkspaceId }
            .flatMap { OverviewRenderGeometry.restAnchor(for: $0) }
        for sectionIndex in workspaceSections.indices {
            let isAnchor = workspaceSections[sectionIndex].workspaceId == anchorWorkspaceId
            for windowIndex in workspaceSections[sectionIndex].windows.indices {
                let overviewFrame = workspaceSections[sectionIndex].windows[windowIndex].overviewFrame
                workspaceSections[sectionIndex].windows[windowIndex].restFrame = isAnchor
                    ? nil
                    : anchor.map { OverviewRenderGeometry.restFrame(for: overviewFrame, anchor: $0) }
            }
        }
    }

    private mutating func rebuildWindowIndex() {
        windowPositionByHandle.removeAll(keepingCapacity: true)
        for sectionIndex in workspaceSections.indices {
            for windowIndex in workspaceSections[sectionIndex].windows.indices {
                let handle = workspaceSections[sectionIndex].windows[windowIndex].handle
                windowPositionByHandle[handle] = WindowPosition(sectionIndex: sectionIndex, windowIndex: windowIndex)
            }
        }
    }

    func windowAt(point: CGPoint) -> OverviewWindowItem? {
        windowHit(at: point)?.window
    }

    func windowHit(at point: CGPoint) -> WindowHit? {
        let adjustedPoint = CGPoint(x: point.x, y: point.y + scrollOffset)
        for section in workspaceSections {
            for window in section.windows.reversed()
                where window.matchesSearch && window.isDisplayed
            {
                if window.overviewFrame.contains(adjustedPoint) {
                    return WindowHit(
                        window: window,
                        isCloseButton: window.closeButtonFrame.contains(adjustedPoint)
                    )
                }
            }
        }
        return nil
    }

    func workspaceSection(at point: CGPoint) -> OverviewWorkspaceSection? {
        let adjustedPoint = CGPoint(x: point.x, y: point.y + scrollOffset)
        for section in workspaceSections where section.sectionFrame.contains(adjustedPoint) {
            return section
        }
        return nil
    }

    func ribbonSection(at point: CGPoint) -> OverviewWorkspaceSection? {
        let adjustedPoint = CGPoint(x: point.x, y: point.y + scrollOffset)
        for section in workspaceSections where section.ribbonFrame.contains(adjustedPoint) {
            return section
        }
        return nil
    }

    func niriColumn(containing handle: WindowHandle, in workspaceId: WorkspaceDescriptor.ID) -> OverviewNiriColumn? {
        niriColumnsByWorkspace[workspaceId]?.first { $0.windowHandles.contains(handle) }
    }

    mutating func revealTab(_ handle: WindowHandle) {
        guard let position = windowPositionByHandle[handle],
              let members = tabGroup(containing: handle, in: workspaceSections[position.sectionIndex].workspaceId)
        else { return }
        for index in workspaceSections[position.sectionIndex].windows.indices {
            let member = workspaceSections[position.sectionIndex].windows[index].handle
            if members.contains(member) {
                workspaceSections[position.sectionIndex].windows[index].isDisplayed = member == handle
            }
        }
    }

    func tabGroup(containing handle: WindowHandle, in workspaceId: WorkspaceDescriptor.ID) -> [WindowHandle]? {
        if let column = niriColumn(containing: handle, in: workspaceId), column.isTabbed {
            return column.windowHandles
        }
        return nil
    }

    func tabbedWindowGroups(in workspaceId: WorkspaceDescriptor.ID) -> [[WindowHandle]] {
        (niriColumnsByWorkspace[workspaceId] ?? []).filter(\.isTabbed).map(\.windowHandles)
    }

    func window(for handle: WindowHandle) -> OverviewWindowItem? {
        guard let position = windowPositionByHandle[handle],
              workspaceSections.indices.contains(position.sectionIndex),
              workspaceSections[position.sectionIndex].windows.indices.contains(position.windowIndex)
        else {
            return nil
        }
        return workspaceSections[position.sectionIndex].windows[position.windowIndex]
    }
}

struct OverviewDragArrangement {
    let monitorId: Monitor.ID
    /// The dragged window; nil when the desktop tile itself is dragged.
    let dragged: WindowHandle?
    /// Every window's frame in the outcome, the dragged one included at its slot.
    var frames: [WindowHandle: CGRect]
    /// Where the dragged window is drawn now: at the pointer, at the size it would get.
    var draggedFrame: CGRect
    /// While the desktop tile is dragged: where it is drawn now, and its windows with it.
    var tileFrame: CGRect?
    var tileMembers: [WindowHandle: CGRect] = [:]
    /// The strip being rearranged.
    var workspaceId: WorkspaceDescriptor.ID?
    /// Where the desktop tile's region is in the outcome, so it makes room like the windows do.
    var tileRegion: CGRect?
    /// The reserved slot: the frame the dragged item will take.
    var slot: CGRect?
}

/// The empty slot drawn where a dragged item will land.
struct OverviewDragSlot: Equatable {
    let workspaceId: WorkspaceDescriptor.ID
    let frame: CGRect
}

extension OverviewLayout {
    func applying(_ arrangement: OverviewDragArrangement) -> OverviewLayout {
        var layout = self
        layout.replaceWorkspaceSections(workspaceSections.map { section in
            var section = section
            for index in section.windows.indices {
                let handle = section.windows[index].handle
                if handle == arrangement.dragged {
                    section.windows[index].overviewFrame = arrangement.draggedFrame
                    section.windows[index].isDisplayed = true
                } else if let frame = arrangement.tileMembers[handle] ?? arrangement.frames[handle] {
                    section.windows[index].overviewFrame = frame
                }
            }
            return section
        })
        if let tileFrame = arrangement.tileFrame ?? arrangement.tileRegion {
            for (workspaceId, columns) in layout.niriColumnsByWorkspace
                where arrangement.workspaceId == nil || arrangement.workspaceId == workspaceId
            {
                layout.niriColumnsByWorkspace[workspaceId] = columns.map {
                    var column = $0
                    if column.isDesktopTile { column.frame = tileFrame }
                    return column
                }
            }
        }
        if let workspaceId = arrangement.workspaceId, let slot = arrangement.slot {
            layout.dragSlot = OverviewDragSlot(workspaceId: workspaceId, frame: slot)
        }
        return layout
    }
}

struct OverviewNiriColumn: Equatable {
    let workspaceId: WorkspaceDescriptor.ID
    let columnIndex: Int
    var frame: CGRect
    let windowHandles: [WindowHandle]
    var isTabbed = false
    var isDesktopTile = false
    /// Which line of the fitted strip it is on, top line first.
    var line = 0
}
