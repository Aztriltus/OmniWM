// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// Which windows the opening zoom can draw from one picture of the whole display, and where each sits in it. Pure, so
/// the geometry and the overlap rule are testable.
///
/// In a tiler the windows on screen do not overlap, so one display picture taken when Overview begins holds every one
/// of them exactly as it looks. Each card shows its window's rectangle of that picture through `contentsRect`; nothing
/// is copied. A window that another window overlaps, that is only partly on screen, or that is in native fullscreen
/// (it lives on its own Space) would show someone else's pixels, so it gets its own still instead.
enum OverviewDisplayCrop {
    struct Window: Equatable {
        /// The window's frame on screen in AppKit global coordinates (origin bottom-left, y up).
        let frame: CGRect
        var isNativeFullscreen = false
        /// Drawn as a card. An inactive tab is not: it hides behind its column's shown tab with the column's frame,
        /// so it can neither be cut out nor cover the shown tab.
        var isDrawn = true
    }

    enum Source: Equatable {
        /// Fully on this display and overlapped by nothing: cut from the display picture.
        case displayPicture
        /// On this display but overlapped, partly off it, or fullscreen: its own full-size still.
        case ownStill
        /// Not on this display: parked off screen or tucked at an edge.
        case offDisplay
    }

    /// Overlaps and edge slivers thinner than this (points) are ignored: a window parked at the screen edge keeps a
    /// one-pixel strip on screen, and neighbouring tiles may share an edge.
    static let tolerance: CGFloat = 2

    /// The source of each window's opening picture, in the order given. Tiles separated by the strip's gaps never
    /// overlap; a window parked at the screen edge shows less than `tolerance` and is off the display; this app's
    /// own panels (tab rails, Overview) are not windows here and are left out of the picture.
    ///
    /// `foreignFrames` are the frames of on-screen windows the tiler does not manage (another process's notification
    /// banner or popover, see `foreignFrames(in:ownProcess:knownWindowIds:)`): a window one of them lies over would
    /// show it baked into its card, so it gets its own still too.
    static func sources(for windows: [Window], displayFrame: CGRect, foreignFrames: [CGRect] = []) -> [Source] {
        let onDisplay = windows.map { $0.isDrawn && isOnDisplay($0.frame, displayFrame: displayFrame) }
        return windows.indices.map { index in
            guard onDisplay[index] else { return .offDisplay }
            let window = windows[index]
            guard !window.isNativeFullscreen,
                  displayFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(window.frame)
            else { return .ownStill }
            for other in windows.indices where other != index && onDisplay[other] {
                if overlaps(window.frame, windows[other].frame) { return .ownStill }
            }
            if foreignFrames.contains(where: { overlaps(window.frame, $0) }) { return .ownStill }
            return .displayPicture
        }
    }

    /// The frames, in AppKit global coordinates, of the on-screen window-server windows (`windows` as
    /// `CGWindowListCopyWindowInfo` gives them) that could be baked into a display picture of a managed window: those
    /// of another process, that are not among `knownWindowIds` (the managed windows, which are checked against each
    /// other already), and that are not the desktop, wallpaper, Dock or menu bar.
    static func foreignFrames(
        in windows: [[String: Any]],
        ownProcess: pid_t,
        knownWindowIds: Set<UInt32>,
        toAppKit: (CGRect) -> CGRect = { ScreenCoordinateSpace.toAppKit(rect: $0) }
    ) -> [CGRect] {
        windows.compactMap { window in
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  layer >= Int(CGWindowLevelForKey(.normalWindow)),
                  layer != Int(CGWindowLevelForKey(.mainMenuWindow)),
                  let owner = window[kCGWindowOwnerPID as String] as? Int, pid_t(owner) != ownProcess,
                  let number = window[kCGWindowNumber as String] as? UInt32, !knownWindowIds.contains(number),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { return nil }
            if layer == Int(CGWindowLevelForKey(.dockWindow)),
               (window[kCGWindowOwnerName as String] as? String) == "Dock"
            {
                return nil
            }
            return toAppKit(frame)
        }
    }

    static func isOnDisplay(_ frame: CGRect, displayFrame: CGRect) -> Bool {
        guard frame.isFiniteNonEmpty else { return false }
        let visible = frame.intersection(displayFrame)
        return !visible.isNull && visible.width > tolerance && visible.height > tolerance
    }

    static func overlaps(_ first: CGRect, _ second: CGRect) -> Bool {
        let shared = first.intersection(second)
        return !shared.isNull && shared.width > tolerance && shared.height > tolerance
    }

    /// The window's rectangle in the display picture, in pixels with the origin at the picture's top-left (the order
    /// of the surface's rows). Edges are rounded to whole pixels.
    static func pixelRect(windowFrame: CGRect, displayFrame: CGRect, pictureWidth: Int, pictureHeight: Int) -> CGRect {
        guard displayFrame.width > 0, displayFrame.height > 0 else { return .null }
        let scaleX = CGFloat(pictureWidth) / displayFrame.width
        let scaleY = CGFloat(pictureHeight) / displayFrame.height
        let left = ((windowFrame.minX - displayFrame.minX) * scaleX).rounded()
        let right = ((windowFrame.maxX - displayFrame.minX) * scaleX).rounded()
        let top = ((displayFrame.maxY - windowFrame.maxY) * scaleY).rounded()
        let bottom = ((displayFrame.maxY - windowFrame.minY) * scaleY).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// A pixel rectangle (top-left origin) as a layer's `contentsRect`. On macOS the unit space of `contentsRect` has
    /// its origin at the bottom of the picture, so the row order is flipped here.
    static func contentsRect(pixelRect: CGRect, pictureWidth: Int, pictureHeight: Int) -> CGRect? {
        guard pictureWidth > 0, pictureHeight > 0, !pixelRect.isNull, !pixelRect.isEmpty else { return nil }
        let width = CGFloat(pictureWidth)
        let height = CGFloat(pictureHeight)
        let unit = CGRect(
            x: pixelRect.minX / width,
            y: (height - pixelRect.maxY) / height,
            width: pixelRect.width / width,
            height: pixelRect.height / height
        )
        let clipped = unit.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return clipped.isNull || clipped.isEmpty ? nil : clipped
    }

    static func contentsRect(
        windowFrame: CGRect,
        displayFrame: CGRect,
        pictureWidth: Int,
        pictureHeight: Int
    ) -> CGRect? {
        contentsRect(
            pixelRect: pixelRect(
                windowFrame: windowFrame, displayFrame: displayFrame,
                pictureWidth: pictureWidth, pictureHeight: pictureHeight
            ),
            pictureWidth: pictureWidth,
            pictureHeight: pictureHeight
        )
    }
}

private extension CGRect {
    var isFiniteNonEmpty: Bool {
        !isNull && !isInfinite && minX.isFinite && minY.isFinite && width.isFinite && height.isFinite
            && width > 0 && height > 0
    }
}
