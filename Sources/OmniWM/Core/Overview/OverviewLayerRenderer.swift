// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

@MainActor
final class OverviewLayerRenderer {
    typealias Colors = OverviewRenderStyle.Colors
    typealias Metrics = OverviewRenderStyle.Metrics
    static let closeRevealKey = "overview.closeReveal"

    let root = CALayer()
    private let backdropGroup = CALayer()
    private var presentationProgress: Double = 0
    private let backdrop = CALayer()
    /// Darkens the wallpaper so the windows stand out.
    private let backdropDim = CALayer()
    static let backdropDimAlpha: CGFloat = 0.38
    private let completionLayer = CALayer()
    private(set) var activeTransition: OverviewNativeTransition?
    var reflowTransition: OverviewNativeTransition?
    private var reflowGeneration: UInt64 = 0
    var reflowArrivals: Set<WindowHandle> = []
    let camera = OverviewPinchCamera()
    let content = CALayer()
    let workspaceChrome = CALayer()
    private let cards = CALayer()
    let selectionOutline = CAShapeLayer()
    let search = CALayer()
    let searchText = OverviewRenderer.textLayer(size: 16, color: Colors.textDimmed, alignment: .center)
    let caret = CALayer()
    private(set) var windowLayers: [WindowHandle: OverviewWindowLayer] = [:]
    /// Cards no window uses right now, kept for the next session (`OverviewReusePool`).
    private var spareCards = OverviewReusePool<OverviewWindowLayer>(capacity: OverviewLayerRenderer.spareCardCapacity)
    /// Enough for a full strip; more than this is let go.
    static let spareCardCapacity = 32
    /// Cards built ahead of the first open.
    static let prewarmedCardCount = 12
    var previewForHandle: ((WindowHandle) -> OverviewPreviewFrame?)?
    var wallpaperForDisplay: ((CGDirectDisplayID, Int) -> CGImage?)?
    private let displayId: CGDirectDisplayID
    var chromeLayout: OverviewLayout?
    var chromeSections: [WorkspaceDescriptor.ID: CALayer] = [:]
    var tabStripLayers: [WindowHandle: CALayer] = [:]
    var columnLayers: [WorkspaceDescriptor.ID: [Int: CALayer]] = [:]
    private var previewAnimationsEnabled = true
    var contentsScale: CGFloat = 1
    /// The wallpaper is looked up once per session, at its first frame.
    private var backdropNeedsRefresh = true

    init(displayId: CGDirectDisplayID = CGMainDisplayID()) {
        self.displayId = displayId
        root.masksToBounds = true
        root.addSublayer(backdropGroup)
        backdropGroup.addSublayer(backdrop)
        backdropGroup.addSublayer(backdropDim)
        backdrop.contentsGravity = .resizeAspectFill
        backdrop.masksToBounds = true
        backdropDim.backgroundColor = CGColor(gray: 0, alpha: Self.backdropDimAlpha)
        root.addSublayer(completionLayer)
        root.addSublayer(camera.layer)
        camera.layer.addSublayer(content)
        content.addSublayer(workspaceChrome)
        content.addSublayer(cards)
        content.addSublayer(selectionOutline)
        root.addSublayer(search)
        search.addSublayer(searchText)
        search.addSublayer(caret)
        selectionOutline.fillColor = nil
        selectionOutline.lineWidth = 2
        search.backgroundColor = Colors.searchBarBackground
        search.borderColor = Colors.searchBarBorder
        search.borderWidth = Metrics.searchBarBorderWidth
        search.cornerRadius = Metrics.searchBarCornerRadius
        caret.backgroundColor = Colors.textWhite
    }

    func updateLayout(
        _ layout: OverviewLayout,
        state: OverviewRenderState,
        caretAnimated: Bool,
        update: OverviewLayoutUpdate = .preserve,
        animationsEnabled: Bool = true
    ) {
        previewAnimationsEnabled = animationsEnabled
        if !animationsEnabled {
            for layers in windowLayers.values { layers.finishPreviewReveal() }
        }
        if update == .immediate || !animationsEnabled { cancelReflow() }
        let reflow = (update == .structural || update == .viewport) && animationsEnabled
            && state.progress == 1 && activeTransition == nil && !root.bounds.isEmpty
        var chromeMotion = reflow || reflowTransition != nil
            ? (tabMotionLayers + columnMotionLayers).map { OverviewLayerMotion($0) } : []
        if reflow, update == .structural {
            reflowArrivals = Set(layout.workspaceSections.flatMap { section in
                section.windows.compactMap { window in
                    window.isDisplayed && windowLayers[window.handle]?.root.isHidden != false ? window.handle : nil
                }
            })
        }
        OverviewRenderer.withoutAnimation {
            reconcileWindows(layout)
            chromeMotion.append(contentsOf: rebuildWorkspaceChrome(layout))
            updateSearch(layout, state: state, caretAnimated: caretAnimated)
            updateSelectionOutline(layout, state: state)
        }
        if reflow {
            reflowGeneration &+= 1
            reflowTransition = OverviewNativeTransition(
                generation: reflowGeneration,
                startTime: CACurrentMediaTime(),
                from: 0,
                to: 1
            )
            updatePresentation(layout, state: state, replacing: true)
            reflowArrivals.removeAll(keepingCapacity: true)
        }
        if let reflowTransition {
            for motion in chromeMotion {
                motion.apply(reflowTransition, at: CACurrentMediaTime(), replacing: reflow)
            }
        }
    }

    func installAnimation(
        _ transition: OverviewNativeTransition,
        layout: OverviewLayout,
        state: OverviewRenderState,
        completion: OverviewAnimationCompletion
    ) {
        reflowTransition = nil
        reflowArrivals.removeAll(keepingCapacity: true)
        activeTransition = transition
        updatePresentation(layout, state: state, replacing: true)
        let animation = transition.makeAnimation(keyPath: "opacity")
        animation.beginTime = completionLayer.convertTime(transition.startTime, from: nil)
        animation.fromValue = 0
        animation.toValue = 1
        animation.delegate = completion
        completionLayer.add(animation, forKey: "overview.completion")
        root.removeAnimation(forKey: Self.closeRevealKey)
        if let reveal = transition.makeCloseReveal() {
            reveal.beginTime = root.convertTime(transition.startTime, from: nil)
            root.add(reveal, forKey: Self.closeRevealKey)
        }
    }

    func cancelAnimation() {
        activeTransition = nil
        reflowTransition = nil
        reflowArrivals.removeAll(keepingCapacity: true)
        completionLayer.removeAnimation(forKey: "overview.completion")
        if root.animation(forKey: Self.closeRevealKey) != nil {
            OverviewRenderer.withoutAnimation {
                root.opacity = OverviewLayerMotion.displayedOpacity(of: root, animationKey: Self.closeRevealKey)
                root.removeAnimation(forKey: Self.closeRevealKey)
            }
        }
        for layer in [backdropGroup, content, workspaceChrome, selectionOutline, search] {
            OverviewLayerMotion.remove(from: layer)
        }
        for layers in windowLayers.values { layers.cancelAnimation() }
        for control in tabMotionLayers { OverviewLayerMotion.remove(from: control) }
        for layer in columnMotionLayers { OverviewLayerMotion.remove(from: layer) }
    }

    func windowHit(at point: CGPoint, layout: OverviewLayout) -> OverviewLayout.WindowHit? {
        let displayedContent = OverviewLayerMotion.displayedFrame(of: content)
        let local = CGPoint(x: point.x - displayedContent.minX, y: point.y - displayedContent.minY)
        for section in layout.workspaceSections.reversed() {
            for window in section.windows.reversed() where window.matchesSearch && window.isDisplayed {
                if let close = windowLayers[window.handle]?.hit(at: local) {
                    return OverviewLayout.WindowHit(window: window, isCloseButton: close)
                }
            }
        }
        return nil
    }

    func updatePresentation(_ layout: OverviewLayout, state: OverviewRenderState, replacing: Bool = false) {
        let time = CACurrentMediaTime()
        if !replacing, reflowTransition != nil, !isReflowing { reflowTransition = nil }
        presentationProgress = state.progress
        let motion = activeTransition.map(captureMotion)
            ?? (reflowTransition == nil ? [] : [OverviewLayerMotion(content)])
        let visible = visibleContentRect(for: layout, state: state)
        OverviewRenderer.withoutAnimation {
            if root.frame != state.bounds {
                root.frame = state.bounds
                backdropGroup.frame = root.bounds
                backdrop.frame = root.bounds
                backdropDim.frame = root.bounds
            }
            if root.opacity != 1 { root.opacity = 1 }
            if backdrop.backgroundColor != state.palette.backdrop { backdrop.backgroundColor = state.palette.backdrop }
            if backdropNeedsRefresh, !root.bounds.isEmpty {
                backdropNeedsRefresh = false
                let pixels = OverviewWallpaperCache.bucketedPixelSize(root.bounds.width * contentsScale)
                let image = OverviewMainThreadProfiler.shared.measure(.wallpaper) {
                    wallpaperForDisplay?(displayId, pixels)
                }
                // The same picture as last session stays in place: no new contents for the render server to take in
                // on the first frame. A different one (the wallpaper changed) replaces it.
                if (backdrop.contents as AnyObject?) !== image { backdrop.contents = image }
            }
            let opacity = Float(state.progress)
            backdropGroup.opacity = opacity
            let contentFrame = root.bounds.offsetBy(dx: 0, dy: -layout.scrollOffset * CGFloat(state.progress))
            if content.frame != contentFrame { content.frame = contentFrame }
            workspaceChrome.opacity = opacity
            selectionOutline.opacity = opacity
            search.opacity = opacity
            for control in tabStripLayers.values { control.opacity = opacity }
            if state.progress < 1 { caret.removeAnimation(forKey: "blink") }
            for section in layout.workspaceSections {
                chromeSections[section.workspaceId]?.isHidden = activeTransition == nil && !OverviewRenderGeometry
                    .shouldRender(
                        frame: OverviewRenderGeometry.sectionCullingFrame(section, progress: state.progress),
                        visibleContentRect: visible
                    )
                updateWindowPresentation(
                    section,
                    anchored: section.workspaceId == layout.anchorWorkspaceId,
                    state: state,
                    visible: visible,
                    pass: (replacing, time)
                )
            }
            if let transition = activeTransition ?? reflowTransition {
                for snapshot in motion { snapshot.apply(transition, at: time, replacing: replacing) }
            }
        }
    }

    /// The dragged window follows the pointer directly; its size keeps springing if it is still changing.
    func moveDraggedWindow(_ handle: WindowHandle, to frame: CGRect) {
        guard let layers = windowLayers[handle] else { return }
        OverviewRenderer.withoutAnimation {
            layers.root.removeAnimation(forKey: "overview.position")
            layers.root.position = CGPoint(
                x: frame.minX + frame.width * layers.root.anchorPoint.x,
                y: frame.minY + frame.height * layers.root.anchorPoint.y
            )
        }
    }

    func updateHover(from previous: WindowHandle?, layout: OverviewLayout, state: OverviewRenderState) {
        OverviewRenderer.withoutAnimation {
            let handles: InlineArray<2, WindowHandle?> = [previous, state.hoveredWindowHandle]
            for index in handles.indices {
                guard let handle = handles[index], let window = layout.window(for: handle) else { continue }
                windowLayers[handle]?.updateEmphasis(window, state: state)
            }
        }
    }

    private func captureMotion(for transition: OverviewNativeTransition) -> [OverviewLayerMotion] {
        [OverviewLayerMotion(backdropGroup), OverviewLayerMotion(content)]
            + [workspaceChrome, selectionOutline, search]
            .map { OverviewLayerMotion($0, response: transition.chromeExitResponse) }
            + tabMotionLayers.map { OverviewLayerMotion($0, response: transition.chromeExitResponse) }
    }

    func updatePreview(_ frame: OverviewPreviewFrame?, for handle: WindowHandle, animated: Bool = true) {
        guard let layers = windowLayers[handle] else { return }
        layers.updatePreview(frame, animated: animated && previewAnimationsEnabled && !layers.root.isHidden)
    }

    func clearPreviews() {
        caret.removeAnimation(forKey: "blink")
        // The wallpaper stays in the layer between sessions; it is looked up again (cached) at the next open.
        backdropNeedsRefresh = true
        for layers in windowLayers.values { layers.updatePreview(nil) }
    }

    func updateContentsScale(_ scale: CGFloat) {
        guard scale != contentsScale else { return }
        contentsScale = scale
        OverviewRenderer.withoutAnimation { updateScale(in: root) }
    }

    private func updateScale(in layer: CALayer) {
        layer.contentsScale = contentsScale
        for sublayer in layer.sublayers ?? [] { updateScale(in: sublayer) }
    }

    /// Builds spare cards ahead of the first open, at the panel's scale, so the first session takes them from the
    /// pool instead of building its layer trees while the fingers move.
    func prewarmCards() {
        OverviewRenderer.withoutAnimation {
            for _ in 0 ..< spareCards.shortfall(for: Self.prewarmedCardCount) {
                let card = OverviewWindowLayer()
                updateScale(in: card.root)
                spareCards.put(card)
            }
        }
    }

    private func reconcileWindows(_ layout: OverviewLayout) {
        let handles = Set(layout.workspaceSections.flatMap { $0.windows.map(\.handle) })
        for handle in windowLayers.keys where !handles.contains(handle) {
            if let removed = windowLayers.removeValue(forKey: handle) {
                removed.updatePreview(nil)
                removed.root.removeFromSuperlayer()
                removed.prepareForReuse()
                spareCards.put(removed)
            }
        }
        var order: [CALayer] = []
        order.reserveCapacity(handles.count)
        for section in layout.workspaceSections {
            for window in section.windows {
                let layers: OverviewWindowLayer
                if let existing = windowLayers[window.handle] {
                    layers = existing
                } else {
                    layers = spareCards.take() ?? OverviewWindowLayer()
                    windowLayers[window.handle] = layers
                    cards.addSublayer(layers.root)
                    layers.updatePreview(previewForHandle?(window.handle))
                }
                layers.updateContent(window, contentsScale: contentsScale)
                order.append(layers.root)
            }
        }
        if cards.sublayers?.elementsEqual(order, by: ===) != true { cards.sublayers = order }
    }
}
