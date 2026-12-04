// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import QuartzCore

/// How a card laid out once at its resting slot is drawn anywhere else during the zoom: a scale about the layer's
/// anchor point and a translation, so the picture, icon, title and ring inside it ride along and nothing is laid out
/// again while it moves. Pure, so the maths is testable.
///
/// Both rectangles are in the card's superlayer coordinates, whichever way its y axis runs: the mapping is linear in
/// each axis and does not care which way is up.
enum OverviewCardTransform {
    /// Where a layer whose bounds are `slot.size` sits so that, untransformed, it covers `slot`.
    static func position(for slot: CGRect, anchorPoint: CGPoint = defaultAnchor) -> CGPoint {
        CGPoint(x: slot.minX + slot.width * anchorPoint.x, y: slot.minY + slot.height * anchorPoint.y)
    }

    static let defaultAnchor = CGPoint(x: 0.5, y: 0.5)

    /// Whether `slot` can carry a transform: finite with both sides positive.
    static func canLayOut(_ slot: CGRect) -> Bool {
        !slot.isNull && !slot.isInfinite && slot.width.isFinite && slot.height.isFinite
            && slot.minX.isFinite && slot.minY.isFinite && slot.width > 0 && slot.height > 0
    }

    /// The transform that draws a layer laid out at `slot` (bounds `slot.size`, positioned with `position(for:)`)
    /// covering `frame` instead. Each axis scales on its own, so a frame of another shape stretches the card.
    static func transform(from slot: CGRect, to frame: CGRect, anchorPoint: CGPoint = defaultAnchor) -> CATransform3D {
        guard canLayOut(slot), frame.width.isFinite, frame.height.isFinite, frame.minX.isFinite, frame.minY.isFinite
        else { return CATransform3DIdentity }
        let scaleX = frame.width / slot.width
        let scaleY = frame.height / slot.height
        var transform = CATransform3DIdentity
        transform.m11 = scaleX
        transform.m22 = scaleY
        transform.m41 = frame.minX - slot.minX + anchorPoint.x * (frame.width - slot.width)
        transform.m42 = frame.minY - slot.minY + anchorPoint.y * (frame.height - slot.height)
        return transform
    }

    /// The rectangle a layer of `bounds` size at `position` covers under `transform` (applied about the anchor point),
    /// in its superlayer's coordinates. Rotation or shear give the bounding box.
    static func frame(
        bounds: CGSize,
        position: CGPoint,
        transform: CATransform3D,
        anchorPoint: CGPoint = defaultAnchor
    ) -> CGRect {
        let left = -anchorPoint.x * bounds.width
        let right = (1 - anchorPoint.x) * bounds.width
        let bottom = -anchorPoint.y * bounds.height
        let top = (1 - anchorPoint.y) * bounds.height
        var minX = CGFloat.infinity
        var maxX = -CGFloat.infinity
        var minY = CGFloat.infinity
        var maxY = -CGFloat.infinity
        for (x, y) in [(left, bottom), (right, bottom), (left, top), (right, top)] {
            let mappedX = position.x + x * transform.m11 + y * transform.m21 + transform.m41
            let mappedY = position.y + x * transform.m12 + y * transform.m22 + transform.m42
            minX = min(minX, mappedX)
            maxX = max(maxX, mappedX)
            minY = min(minY, mappedY)
            maxY = max(maxY, mappedY)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The rectangle a card laid out at `slot` covers under `transform`.
    static func frame(of slot: CGRect, under transform: CATransform3D, anchorPoint: CGPoint = defaultAnchor) -> CGRect {
        frame(
            bounds: slot.size,
            position: position(for: slot, anchorPoint: anchorPoint),
            transform: transform,
            anchorPoint: anchorPoint
        )
    }
}
