// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

extension OverviewLayerRenderer {
    func rebuildWorkspaceChrome(_ layout: OverviewLayout) -> [OverviewLayerMotion] {
        guard workspaceChromeNeedsUpdate(layout) else { return [] }
        chromeLayout = layout
        workspaceChrome.sublayers = nil
        overflowPills.sublayers = nil
        var tabHandles: Set<WindowHandle> = []
        var newMaskMotion: [OverviewLayerMotion] = []
        chromeSections.removeAll(keepingCapacity: true)
        let workspaceIds = Set(layout.workspaceSections.map(\.workspaceId))
        for id in columnLayers.keys where !workspaceIds.contains(id) { columnLayers.removeValue(forKey: id) }
        for section in layout.workspaceSections {
            let sectionLayer = CALayer()
            workspaceChrome.addSublayer(sectionLayer)
            chromeSections[section.workspaceId] = sectionLayer
            addColumnChrome(section, layout: layout, to: sectionLayer)
            for control in layout.tabControls(for: section) {
                guard let window = layout.window(for: control.handle),
                      let card = windowLayers[control.handle] else { continue }
                if let motion = reconcileTabControl(control, window: window, card: card) {
                    newMaskMotion.append(motion)
                }
                tabHandles.insert(control.handle)
            }
        }
        for handle in tabControlLayers.keys where !tabHandles.contains(handle) {
            tabControlLayers.removeValue(forKey: handle)?.removeFromSuperlayer()
        }
        return newMaskMotion
    }

    private func reconcileTabControl(
        _ control: OverviewTabControl,
        window: OverviewWindowItem,
        card: OverviewWindowLayer
    ) -> OverviewLayerMotion? {
        let frame = control.frame.offsetBy(dx: -window.overviewFrame.minX, dy: -window.overviewFrame.minY)
        let previousLayer = tabControlLayers[control.handle]
        let layer: CALayer
        if let previousLayer {
            layer = previousLayer
        } else {
            previousLayer?.removeFromSuperlayer()
            layer = CALayer()
        }
        layer.frame = frame
        updateTabControlLayer(layer, control: control)
        layer.mask = nil
        if layer.superlayer !== card.root { card.root.addSublayer(layer) }
        tabControlLayers[control.handle] = layer
        return nil
    }

    private func updateTabControlLayer(_ layer: CALayer, control: OverviewTabControl) {
        layer.backgroundColor = Colors.overflowPillBackground
        layer.cornerRadius = min(layer.bounds.height / 2, 12)
        if layer.sublayers == nil {
            layer.sublayers = OverviewTabControl.Segment.allCases.map { _ in
                OverviewRenderer.textLayer(size: 12, color: Colors.textWhite, alignment: .center)
            }
        }
        for (segment, child) in zip(OverviewTabControl.Segment.allCases, layer.sublayers ?? []) {
            guard let text = child as? CATextLayer else { continue }
            text.isHidden = false
            let frame = control.frame(for: segment).offsetBy(dx: -control.frame.minX, dy: -control.frame.minY)
            text.frame = CGRect(x: frame.minX, y: (frame.height - 15) / 2, width: frame.width, height: 15)
            text.string = control.label(for: segment)
            text.opacity = control.isEnabled(segment) ? 1 : 0.35
            text.contentsScale = contentsScale
        }
    }

    func workspaceChromeNeedsUpdate(_ layout: OverviewLayout) -> Bool {
        guard let previous = chromeLayout,
              previous.niriColumnsByWorkspace == layout.niriColumnsByWorkspace,
              previous.workspaceSections.count == layout.workspaceSections.count
        else { return true }
        return zip(previous.workspaceSections, layout.workspaceSections).contains { previous, next in
            previous.workspaceId != next.workspaceId || previous.name != next.name
                || previous.isActive != next.isActive || previous.labelFrame != next.labelFrame
                || previous.visibleFrame != next.visibleFrame
                || previous.ribbonFrame != next.ribbonFrame
                || previous.hiddenColumnsBefore != next.hiddenColumnsBefore
                || previous.hiddenColumnsAfter != next.hiddenColumnsAfter
                || previous.windows.count != next.windows.count
                || zip(previous.windows, next.windows)
                .contains { pair in
                    pair.0.handle != pair.1.handle || pair.0.overviewFrame != pair.1.overviewFrame || pair.0
                        .isDisplayed != pair.1.isDisplayed
                        || pair.0.matchesSearch != pair.1.matchesSearch
                }
        }
    }

    func updateSearch(_ layout: OverviewLayout, state: OverviewRenderState, caretAnimated: Bool) {
        search.frame = layout.searchBarFrame
        search.isHidden = state.searchQuery.isEmpty
        let text = state.searchQuery
        if searchText.string as? String != text { searchText.string = text }
        searchText.foregroundColor = state.searchQuery.isEmpty ? Colors.textDimmed : Colors.textWhite
        let textWidth = max(0, search.bounds.width - 124)
        let rowHeight = search.bounds.height / 2
        searchText.fontSize = min(16, max(11, rowHeight - 3))
        searchText.frame = CGRect(
            x: 62,
            y: rowHeight - 1,
            width: textWidth,
            height: rowHeight
        )
        searchText.contentsScale = contentsScale
        let width = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: searchText.fontSize)])
            .width
        caret.frame = CGRect(
            x: min(search.bounds.midX + width / 2 + 2, search.bounds.maxX - 64),
            y: rowHeight + 1,
            width: 2,
            height: max(8, rowHeight - 5)
        )
        caret.isHidden = state.searchQuery.isEmpty
        if !caret.isHidden, caretAnimated {
            if caret.animation(forKey: "blink") == nil {
                let animation = CABasicAnimation(keyPath: "opacity")
                animation.fromValue = 1
                animation.toValue = 0
                animation.duration = .pi / 3
                animation.autoreverses = true
                animation.repeatCount = .infinity
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                caret.add(animation, forKey: "blink")
            }
        } else {
            caret.removeAnimation(forKey: "blink")
            caret.opacity = 1
        }
    }

    func updateSelectionOutline(_ layout: OverviewLayout, state: OverviewRenderState) {
        selectionOutline.path = nil
        selectionOutline.strokeColor = state.palette.selectedBorder
        guard let selection = state.selection, selection.windowHandle == nil,
              let frame = selection.frame(in: layout) else { return }
        selectionOutline.path = CGPath(
            roundedRect: frame.insetBy(dx: -3, dy: -3),
            cornerWidth: 12,
            cornerHeight: 12,
            transform: nil
        )
    }
}
