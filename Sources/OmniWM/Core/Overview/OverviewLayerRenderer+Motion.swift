// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

extension OverviewLayerRenderer {
    var columnMotionLayers: [CALayer] {
        columnLayers.values.flatMap(\.values)
    }

    var tabMotionLayers: [CALayer] {
        tabStripLayers.values.flatMap { [$0] + ($0.sublayers ?? []) }
    }

    var isReflowing: Bool {
        reflowTransition != nil && (
            content.animation(forKey: "overview.position") != nil
                || windowLayers.values.contains(where: \.isAnimating)
                || tabStripLayers.values.contains(where: {
                    $0.animation(forKey: "overview.position") != nil || $0.animation(forKey: "overview.bounds") != nil
                })
        )
    }

    func cancelReflow() {
        guard reflowTransition != nil else { return }
        reflowTransition = nil
        reflowArrivals.removeAll(keepingCapacity: true)
        OverviewLayerMotion.remove(from: content)
        for layers in windowLayers.values { layers.cancelAnimation() }
        for control in tabMotionLayers { OverviewLayerMotion.remove(from: control) }
        for layer in columnMotionLayers { OverviewLayerMotion.remove(from: layer) }
    }

    func freezingReflow(in layout: OverviewLayout) -> OverviewLayout {
        guard isReflowing else { return layout }
        var frozen = layout
        frozen.scrollOffset = -OverviewLayerMotion.displayedFrame(of: content).minY
        OverviewRenderer.withoutAnimation {
            for control in tabMotionLayers + columnMotionLayers {
                control.frame = OverviewLayerMotion.displayedFrame(of: control)
                OverviewLayerMotion.remove(from: control)
            }
        }
        chromeLayout = nil
        frozen.replaceWorkspaceSections(layout.workspaceSections.map { section in
            var section = section
            for index in section.windows.indices {
                if let layers = windowLayers[section.windows[index].handle] {
                    section.windows[index].overviewFrame = layers.displayedFrame
                }
            }
            return section
        })
        for section in frozen.workspaceSections {
            frozen.niriColumnsByWorkspace[section.workspaceId] = frozen.niriColumnsByWorkspace[section.workspaceId]?
                .map {
                    var column = $0
                    if let layer = columnLayers[section.workspaceId]?[column.columnIndex] {
                        column.frame = layer.frame
                    }
                    return column
                }
        }
        return frozen
    }

    /// The tab whose icon is under `point`, as drawn now.
    func tab(at point: CGPoint, layout: OverviewLayout) -> WindowHandle? {
        let displayedContent = OverviewLayerMotion.displayedFrame(of: content)
        let local = CGPoint(x: point.x - displayedContent.minX, y: point.y - displayedContent.minY)
        for section in layout.workspaceSections.reversed() {
            for strip in layout.tabStrips(for: section) {
                guard let layers = windowLayers[strip.handle], !layers.root.isHidden,
                      let stripLayer = tabStripLayers[strip.handle] else { continue }
                let card = layers.displayedFrame
                let frame = OverviewLayerMotion.displayedFrame(of: stripLayer).offsetBy(dx: card.minX, dy: card.minY)
                guard frame.contains(local) else { continue }
                // The strip as laid out, moved to where it is drawn now.
                let shift = CGPoint(x: frame.minX - strip.frame.minX, y: frame.minY - strip.frame.minY)
                return strip.tab(at: CGPoint(x: local.x - shift.x, y: local.y - shift.y))
            }
        }
        return nil
    }

    func layoutPoint(at point: CGPoint, layout: OverviewLayout) -> CGPoint {
        let displayed = OverviewLayerMotion.displayedFrame(of: content)
        return CGPoint(x: point.x - displayed.minX, y: point.y - displayed.minY - layout.scrollOffset)
    }

    func visibleContentRect(for layout: OverviewLayout, state: OverviewRenderState) -> CGRect {
        let visible = OverviewRenderGeometry.visibleContentRect(
            bounds: state.bounds,
            scrollOffset: layout.scrollOffset,
            progress: state.progress,
            transitioning: activeTransition != nil
        )
        guard reflowTransition != nil else { return visible }
        let displayed = OverviewLayerMotion.displayedFrame(of: content)
        return visible.union(state.bounds.offsetBy(dx: -displayed.minX, dy: -displayed.minY))
    }

    func updateWindowPresentation(
        _ section: OverviewWorkspaceSection,
        anchored: Bool,
        state: OverviewRenderState,
        visible: CGRect,
        pass: (replacing: Bool, time: CFTimeInterval)
    ) {
        // The open and close zoom, finger-tracked or springing, moves cards by transform alone.
        let zooming = activeTransition != nil || state.progress != 1
        for window in section.windows {
            let frame = window.interpolatedFrame(progress: state.progress)
            guard let layers = windowLayers[window.handle] else { continue }
            let transition = activeTransition ?? reflowTransition
            if reflowArrivals.contains(window.handle) {
                layers.updateGeometry(window, frame: frame, state: state, anchored: anchored)
                layers.root.opacity = 0
            }
            let isDragged = window.handle == state.draggedWindowHandle
            let zPosition: CGFloat = isDragged ? 1 : 0
            if layers.root.zPosition != zPosition { layers.root.zPosition = zPosition }
            let hidden = !isDragged && (!window.isDisplayed || !OverviewRenderGeometry.shouldRender(
                frame: activeTransition != nil
                    ? (window.restFrame ?? window.originalFrame).union(window.overviewFrame)
                    : (reflowTransition == nil ? frame : layers.displayedFrame.union(frame)),
                visibleContentRect: visible
            ))
            if layers.root.isHidden != hidden { layers.root.isHidden = hidden }
            layers.updateGeometry(
                window,
                frame: frame,
                state: state,
                transition: transition,
                replacing: pass.replacing,
                time: pass.time,
                anchored: anchored,
                zooming: zooming
            )
        }
    }
}
