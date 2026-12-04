// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

extension OverviewLayerRenderer {
    func rebuildWorkspaceChrome(_ layout: OverviewLayout) -> [OverviewLayerMotion] {
        guard workspaceChromeNeedsUpdate(layout) else { return [] }
        chromeLayout = layout
        workspaceChrome.sublayers = nil
        var tabHandles: Set<WindowHandle> = []
        chromeSections.removeAll(keepingCapacity: true)
        let workspaceIds = Set(layout.workspaceSections.map(\.workspaceId))
        for id in columnLayers.keys where !workspaceIds.contains(id) { columnLayers.removeValue(forKey: id) }
        for section in layout.workspaceSections {
            let sectionLayer = CALayer()
            workspaceChrome.addSublayer(sectionLayer)
            chromeSections[section.workspaceId] = sectionLayer
            addColumnChrome(section, layout: layout, to: sectionLayer)
            for strip in layout.tabStrips(for: section) {
                guard let window = layout.window(for: strip.handle),
                      let card = windowLayers[strip.handle] else { continue }
                reconcileTabStrip(strip, window: window, card: card, layout: layout)
                tabHandles.insert(strip.handle)
            }
        }
        for handle in tabStripLayers.keys where !tabHandles.contains(handle) {
            tabStripLayers.removeValue(forKey: handle)?.removeFromSuperlayer()
        }
        return []
    }

    /// The tab icons ride on the shown tab's card, so they move with it.
    private func reconcileTabStrip(
        _ strip: OverviewTabStrip,
        window: OverviewWindowItem,
        card: OverviewWindowLayer,
        layout: OverviewLayout
    ) {
        let layer = tabStripLayers[strip.handle] ?? CALayer()
        layer.frame = strip.frame.offsetBy(dx: -window.overviewFrame.minX, dy: -window.overviewFrame.minY)
        layer.backgroundColor = Colors.tabStripBackground
        layer.cornerRadius = layer.bounds.height / 2
        var icons = layer.sublayers ?? []
        while icons.count < strip.icons.count {
            let icon = CALayer()
            icon.contentsGravity = .resizeAspect
            icon.minificationFilter = .trilinear
            layer.addSublayer(icon)
            icons.append(icon)
        }
        while icons.count > strip.icons.count { icons.removeLast().removeFromSuperlayer() }
        for (icon, tab) in zip(icons, strip.icons) {
            icon.frame = tab.frame.offsetBy(dx: -strip.frame.minX, dy: -strip.frame.minY)
            let image = layout.window(for: tab.handle)?.appIcon
            if (icon.contents as AnyObject?) !== image { icon.contents = image }
            icon.opacity = tab.handle == strip.handle ? 1 : 0.5
            icon.contentsScale = contentsScale
        }
        if layer.superlayer !== card.root { card.root.addSublayer(layer) }
        tabStripLayers[strip.handle] = layer
    }

    func workspaceChromeNeedsUpdate(_ layout: OverviewLayout) -> Bool {
        guard let previous = chromeLayout,
              previous.niriColumnsByWorkspace == layout.niriColumnsByWorkspace,
              previous.dragSlot == layout.dragSlot,
              previous.workspaceSections.count == layout.workspaceSections.count
        else { return true }
        return zip(previous.workspaceSections, layout.workspaceSections).contains { previous, next in
            previous.workspaceId != next.workspaceId || previous.name != next.name
                || previous.isActive != next.isActive || previous.labelFrame != next.labelFrame
                || previous.visibleFrame != next.visibleFrame
                || previous.ribbonFrame != next.ribbonFrame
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
