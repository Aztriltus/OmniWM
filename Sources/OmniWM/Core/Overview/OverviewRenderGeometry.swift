// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import CoreText
import Foundation

enum OverviewRenderGeometry {
    struct RestAnchor: Equatable {
        let overviewBounds: CGRect
        let restBounds: CGRect
    }

    static func restAnchor(for section: OverviewWorkspaceSection) -> RestAnchor? {
        if section.visibleFrame.width > 0, section.visibleFrame.height > 0,
           section.viewportFrame.width > 0, section.viewportFrame.height > 0
        {
            return RestAnchor(overviewBounds: section.visibleFrame, restBounds: section.viewportFrame)
        }
        let overviewBounds = section.windows.reduce(CGRect.null) { $0.union($1.overviewFrame) }
        let restBounds = section.windows.reduce(CGRect.null) { $0.union($1.originalFrame) }
        guard overviewBounds.width > 0, overviewBounds.height > 0,
              restBounds.width > 0, restBounds.height > 0,
              overviewBounds.width.isFinite, overviewBounds.height.isFinite,
              restBounds.width.isFinite, restBounds.height.isFinite
        else {
            return nil
        }
        return RestAnchor(overviewBounds: overviewBounds, restBounds: restBounds)
    }

    static func restFrame(for overviewFrame: CGRect, anchor: RestAnchor) -> CGRect {
        let scaleX = anchor.restBounds.width / anchor.overviewBounds.width
        let scaleY = anchor.restBounds.height / anchor.overviewBounds.height
        return CGRect(
            x: anchor.restBounds.minX + (overviewFrame.minX - anchor.overviewBounds.minX) * scaleX,
            y: anchor.restBounds.minY + (overviewFrame.minY - anchor.overviewBounds.minY) * scaleY,
            width: overviewFrame.width * scaleX,
            height: overviewFrame.height * scaleY
        )
    }

    static func visibleContentRect(
        bounds: CGRect,
        scrollOffset: CGFloat,
        progress: Double = 1,
        transitioning: Bool = false
    ) -> CGRect {
        let visible = bounds.offsetBy(dx: 0, dy: scrollOffset * (transitioning ? 1 : CGFloat(progress)))
        return transitioning ? bounds.union(visible) : visible
    }

    static func shouldRender(frame: CGRect, visibleContentRect: CGRect) -> Bool {
        frame.intersects(visibleContentRect.insetBy(dx: -8, dy: -8))
    }

    static func sectionCullingFrame(
        _ section: OverviewWorkspaceSection,
        progress: Double
    ) -> CGRect {
        section.windows.reduce(section.sectionFrame.union(section.labelFrame)) { frame, window in
            frame.union(window.interpolatedFrame(progress: progress))
        }
    }

    /// Where a card's picture is drawn inside the card: the whole card when the picture has the card's shape to
    /// within `pictureShapeTolerance` (every source does: the display crop is the window's rectangle, stills and
    /// streams are asked for in the window's shape and differ only by rounding to whole pixels), so no source leaves
    /// a sliver on any side and switching source never moves it; otherwise fitted and centred.
    /// `inset` is how far `bounds` lies inside the card on every side: the shape compared is the card's.
    static func pictureRect(contentSize: CGSize, in bounds: CGRect, inset: CGFloat = 0) -> CGRect {
        let card = bounds.insetBy(dx: -inset, dy: -inset)
        guard contentSize.width > 0, contentSize.height > 0, card.width > 0, card.height > 0 else { return bounds }
        let mismatch = (contentSize.width / contentSize.height) / (card.width / card.height)
        if abs(mismatch - 1) <= pictureShapeTolerance { return bounds }
        return aspectFitRect(contentSize: contentSize, in: bounds)
    }

    /// 1.5%: a whole-pixel rounding of a picture down to 70 pixels on a side, and the card's 1 pt inset, never a
    /// letterboxed picture (those were off by 3% and more).
    static let pictureShapeTolerance: CGFloat = 0.015

    static func aspectFitRect(contentSize: CGSize, in bounds: CGRect) -> CGRect {
        guard contentSize.width > 0, contentSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }

        let scale = min(bounds.width / contentSize.width, bounds.height / contentSize.height)
        let fittedSize = CGSize(width: contentSize.width * scale, height: contentSize.height * scale)
        return CGRect(
            x: bounds.minX + (bounds.width - fittedSize.width) / 2,
            y: bounds.minY + (bounds.height - fittedSize.height) / 2,
            width: fittedSize.width,
            height: fittedSize.height
        )
    }
}
