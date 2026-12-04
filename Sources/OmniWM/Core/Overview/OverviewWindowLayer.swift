// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import IOSurface
import QuartzCore

/// One window's card: its picture, darkened at rest by a scrim under a large app icon, at full strength with its title when under
/// the pointer, selected or dragged (`OverviewCardEmphasis`).
@MainActor
final class OverviewWindowLayer {
    private typealias Colors = OverviewRenderStyle.Colors
    private typealias Metrics = OverviewRenderStyle.Metrics

    let root = CALayer()
    let thumbnail = CALayer()
    private let thumbnailClip = CALayer()
    /// Black over the picture at rest, inside the card's rounded corners, so the icon reads over any window.
    private let scrim = CALayer()
    private let dimming = CALayer()
    let border = CALayer()
    private var contentsScale: CGFloat = 1
    /// The app's icon, large in the middle of a resting card.
    let icon = CALayer()
    /// The window's title, on one line under an active card.
    let title = OverviewRenderer.textLayer(size: 12, color: Colors.textWhite, alignment: .center)
    private let closeButton = CALayer()
    private let closeMark = CAShapeLayer()
    private(set) var preview: OverviewPreviewFrame?
    private var previewContentSize = CGSize.zero
    private var activeTransition: OverviewNativeTransition?
    private(set) var emphasis: OverviewCardEmphasis = .resting
    private static let titleHeight: CGFloat = 16
    private static let titleSpacing: CGFloat = 6

    init() {
        root.backgroundColor = Colors.cardBackground
        root.cornerRadius = Metrics.windowCornerRadius
        root.shadowColor = CGColor(gray: 0, alpha: 1)
        root.shadowOffset = CGSize(width: 0, height: -6)
        root.shadowRadius = 16
        root.addSublayer(thumbnailClip)
        thumbnailClip.cornerRadius = Metrics.windowCornerRadius - 1
        thumbnailClip.masksToBounds = true
        thumbnailClip.addSublayer(thumbnail)
        thumbnail.contentsGravity = .resize
        // Pictures are captured near the size they are drawn; whatever shrinking remains is filtered, never sampled.
        thumbnail.minificationFilter = .trilinear
        thumbnail.magnificationFilter = .linear
        thumbnailClip.addSublayer(scrim)
        scrim.backgroundColor = Colors.cardScrim
        scrim.opacity = 0
        root.addSublayer(dimming)
        dimming.backgroundColor = Colors.windowDimmed
        dimming.cornerRadius = Metrics.windowCornerRadius
        root.addSublayer(icon)
        icon.contentsGravity = .resizeAspect
        icon.minificationFilter = .trilinear
        icon.shadowColor = CGColor(gray: 0, alpha: 1)
        icon.shadowOpacity = 0.4
        icon.shadowRadius = 8
        icon.shadowOffset = CGSize(width: 0, height: -3)
        root.addSublayer(title)
        title.shadowColor = CGColor(gray: 0, alpha: 1)
        title.shadowOpacity = 0.9
        title.shadowRadius = 3
        title.shadowOffset = .zero
        title.opacity = 0
        root.addSublayer(border)
        border.cornerRadius = Metrics.windowCornerRadius
        root.addSublayer(closeButton)
        closeButton.cornerRadius = Metrics.closeButtonSize / 2
        closeButton.addSublayer(closeMark)
        closeMark.strokeColor = Colors.closeButtonX
        closeMark.lineWidth = 2
        closeMark.lineCap = .round
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 6, y: 6))
        path.addLine(to: CGPoint(x: 14, y: 14))
        path.move(to: CGPoint(x: 14, y: 6))
        path.addLine(to: CGPoint(x: 6, y: 14))
        closeMark.path = path
    }

    func updateContent(_ window: OverviewWindowItem, contentsScale: CGFloat) {
        self.contentsScale = contentsScale
        let text = window.title.isEmpty ? window.appName : window.title
        if title.string as? String != text { title.string = text }
        if (icon.contents as AnyObject?) !== window.appIcon { icon.contents = window.appIcon }
        title.contentsScale = contentsScale
        icon.contentsScale = contentsScale
    }

    /// Places the card at `frame`. While `zooming` (the open or close transition, finger-tracked or springing) the
    /// card stays laid out at its resting slot and only its transform and opacities change, so no sublayer is laid
    /// out, no path is rebuilt and no text is redrawn per frame; at rest it is laid out at `frame` with no transform.
    func updateGeometry(
        _ window: OverviewWindowItem,
        frame: CGRect,
        state: OverviewRenderState,
        transition: OverviewNativeTransition? = nil,
        replacing: Bool = false,
        time: CFTimeInterval = CACurrentMediaTime(),
        anchored: Bool = false,
        zooming: Bool = false
    ) {
        let motion = transition.map { _ in motionLayers.map { OverviewLayerMotion($0) } } ?? []
        activeTransition = transition
        let slot = zooming && OverviewCardTransform.canLayOut(window.overviewFrame) ? window.overviewFrame : frame
        layOut(at: slot)
        let transform = slot == frame
            ? CATransform3DIdentity
            : OverviewCardTransform.transform(from: slot, to: frame, anchorPoint: root.anchorPoint)
        if !CATransform3DEqualToTransform(root.transform, transform) { root.transform = transform }
        let coverage = anchored && preview != nil ? 1 : state.progress
        Self.set(&root.opacity, Float(coverage * (window.matchesSearch ? 1 : 0.3)))
        if dimming.isHidden != window.matchesSearch { dimming.isHidden = window.matchesSearch }
        // A soft shadow at rest. While the zoom or a reflow is moving the card its explicit path would lag the
        // animated bounds, so the shadow waits until the card has landed. While the fingers carry the zoom there is
        // no shadow either: a shadow pass the render server must redraw every frame for every card.
        Self.set(&root.shadowOpacity, transition == nil && !zooming && state.progress >= 1 ? 0.32 : 0)
        // The title's text shadow has no path (its shape is the glyphs), so it costs an offscreen pass per frame while
        // it fades in during the zoom; it is drawn only once the card is at rest.
        Self.set(&title.shadowOpacity, zooming || transition != nil ? 0 : 0.9)
        updateEmphasis(window, state: state)
        if let transition {
            for snapshot in motion { snapshot.apply(transition, at: time, replacing: replacing) }
        }
    }

    /// Lays the card and everything in it out at `slot`, only when its size or place changed.
    private func layOut(at slot: CGRect) {
        let bounds = CGRect(origin: .zero, size: slot.size)
        let position = OverviewCardTransform.position(for: slot, anchorPoint: root.anchorPoint)
        if root.position != position { root.position = position }
        guard root.bounds != bounds else { return }
        root.bounds = bounds
        thumbnailClip.frame = bounds.insetBy(dx: Metrics.thumbnailInset, dy: Metrics.thumbnailInset)
        scrim.frame = thumbnailClip.bounds
        updateThumbnailGeometry()
        dimming.frame = bounds
        border.frame = bounds
        closeButton.frame = CGRect(
            x: bounds.maxX - Metrics.closeButtonSize - Metrics.closeButtonPadding,
            y: bounds.maxY - Metrics.closeButtonSize - Metrics.closeButtonPadding,
            width: Metrics.closeButtonSize,
            height: Metrics.closeButtonSize
        )
        title.frame = CGRect(
            x: bounds.minX - 20,
            y: bounds.minY - Self.titleSpacing - Self.titleHeight,
            width: bounds.width + 40,
            height: Self.titleHeight
        )
        root.shadowPath = CGPath(
            roundedRect: bounds,
            cornerWidth: Metrics.windowCornerRadius,
            cornerHeight: Metrics.windowCornerRadius,
            transform: nil
        )
        iconLayout = nil
    }

    /// Selection ring, close button and the card's state. A change of state at rest springs between the two looks.
    func updateEmphasis(_ window: OverviewWindowItem, state: OverviewRenderState, animated: Bool = true) {
        let selected = window.handle == state.selectedWindowHandle
        let hovered = window.handle == state.hoveredWindowHandle
        let next = OverviewCardEmphasis.of(
            window.handle,
            hovered: state.hoveredWindowHandle,
            selected: state.selectedWindowHandle,
            dragged: state.draggedWindowHandle
        )
        let springs = animated && next != emphasis && activeTransition == nil && state.progress >= 1
            ? [scrim, icon, title].map { OverviewLayerMotion($0, response: OverviewCardEmphasis.response) }
            : []
        emphasis = next
        applyAppearance(next.appearance(progress: state.progress))
        if !springs.isEmpty {
            let now = CACurrentMediaTime()
            let spring = OverviewNativeTransition(
                generation: 0, startTime: now, from: 0, to: 1, response: OverviewCardEmphasis.response
            )
            for motion in springs { motion.apply(spring, at: now, replacing: true) }
        }
        let borderColor = OverviewRenderer.borderColor(isSelected: selected, isHovered: hovered, palette: state.palette)
        if border.borderColor != borderColor { border.borderColor = borderColor }
        Self.set(&border.borderWidth, selected ? Metrics.selectedBorderWidth : Metrics.windowBorderWidth)
        if closeButton.isHidden == hovered { closeButton.isHidden = !hovered }
        let closeBackground = hovered && state.closeButtonHovered ? Colors.closeButtonHover : Colors
            .closeButtonBackground
        if closeButton.backgroundColor != closeBackground { closeButton.backgroundColor = closeBackground }
    }

    /// The icon's place for the card's bounds and the icon scale, kept so it is computed once per change.
    private var iconLayout: (bounds: CGRect, scale: CGFloat)?

    private func applyAppearance(_ appearance: OverviewCardEmphasis.Appearance) {
        Self.set(&scrim.opacity, appearance.scrimOpacity)
        let bounds = root.bounds
        if iconLayout?.bounds != bounds || iconLayout?.scale != appearance.iconScale {
            iconLayout = (bounds, appearance.iconScale)
            let side = min(OverviewCardEmphasis.iconSide(for: bounds.size), min(bounds.width, bounds.height) * 0.8)
                * appearance.iconScale
            icon.frame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
            // An app icon's outline is a rounded square; the explicit path spares the render server a shadow pass.
            icon.shadowPath = CGPath(
                roundedRect: icon.bounds.insetBy(dx: side * 0.1, dy: side * 0.1),
                cornerWidth: side * 0.18,
                cornerHeight: side * 0.18,
                transform: nil
            )
        }
        Self.set(&icon.opacity, appearance.iconOpacity)
        Self.set(&title.opacity, appearance.titleOpacity)
    }

    /// Sets a layer property only when it changes, so an unchanged frame adds nothing to the transaction.
    private static func set<Value: Equatable>(_ property: inout Value, _ value: Value) {
        if property != value { property = value }
    }

    func updatePreview(_ frame: OverviewPreviewFrame?, animated: Bool = false) {
        if frame == nil || !animated { finishPreviewReveal() }
        guard preview !== frame else { return }
        let previous = preview
        let motion = activeTransition.map { _ in OverviewLayerMotion(thumbnail) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { withExtendedLifetime(previous) {} }
        preview = frame
        thumbnail.contents = frame?.surface
        thumbnail.contentsRect = frame?.contentsRect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        if let frame {
            previewContentSize = CGSize(
                width: CGFloat(frame.surface.width) * frame.contentsRect.width,
                height: CGFloat(frame.surface.height) * frame.contentsRect.height
            )
        } else {
            previewContentSize = .zero
        }
        updateThumbnailGeometry()
        if let activeTransition { motion?.apply(activeTransition, at: CACurrentMediaTime(), replacing: false) }
        if previous == nil, let frame, !frame.isDisplayCrop, animated {
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = 0
            animation.toValue = 1
            animation.duration = 0.15
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            thumbnail.add(animation, forKey: "overview.previewReveal")
        }
        CATransaction.commit()
    }

    /// Back to a blank card for the spare pool: no picture, no motion, no transform, no state from its last window.
    func prepareForReuse() {
        cancelAnimation()
        finishPreviewReveal()
        root.transform = CATransform3DIdentity
        root.isHidden = false
        root.zPosition = 0
        emphasis = .resting
        iconLayout = nil
        icon.contents = nil
        title.string = nil
        // Chrome (tab icons) rides on cards as extra sublayers; it belongs to the window, not to the card.
        let own: [CALayer] = [thumbnailClip, dimming, icon, title, border, closeButton]
        for sublayer in root.sublayers ?? [] where !own.contains(where: { $0 === sublayer }) {
            sublayer.removeFromSuperlayer()
        }
    }

    func finishPreviewReveal() {
        thumbnail.removeAnimation(forKey: "overview.previewReveal")
    }

    private var motionLayers: [CALayer] {
        [root, thumbnailClip, thumbnail, scrim, dimming, border, icon, title, closeButton]
    }

    func cancelAnimation() {
        activeTransition = nil
        for layer in motionLayers { OverviewLayerMotion.remove(from: layer) }
    }

    func hit(at point: CGPoint) -> Bool? {
        let frame = displayedFrame
        let bounds = OverviewLayerMotion.displayedBounds(of: root)
        guard !root.isHidden, OverviewLayerMotion.displayedOpacity(of: root) > 0,
              frame.contains(point), frame.width > 0, frame.height > 0 else { return nil }
        // Back into the card's own coordinates, undoing any zoom transform.
        let local = CGPoint(
            x: (point.x - frame.minX) * bounds.width / frame.width + bounds.minX,
            y: (point.y - frame.minY) * bounds.height / frame.height + bounds.minY
        )
        return OverviewLayerMotion.displayedFrame(of: closeButton).contains(local)
    }

    var displayedFrame: CGRect {
        OverviewLayerMotion.displayedFrame(of: root)
    }

    var isAnimating: Bool {
        root.animation(forKey: "overview.position") != nil
            || root.animation(forKey: "overview.bounds") != nil
            || root.animation(forKey: "overview.opacity") != nil
            || root.animation(forKey: "overview.transform") != nil
    }

    private func updateThumbnailGeometry() {
        thumbnail.frame = OverviewRenderGeometry.pictureRect(
            contentSize: previewContentSize,
            in: thumbnailClip.bounds,
            inset: Metrics.thumbnailInset
        )
    }
}
