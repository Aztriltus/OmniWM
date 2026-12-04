// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Which windows the opening zoom can draw from one picture of the whole display, and where each sits in it. Pure, so
/// the geometry and the overlap rule are testable.
///
/// The display picture holds only the windows shown as cards (`SCContentFilter(display:including:)`), composited in
/// their real places on an otherwise empty display-sized picture. No other process's window, visible or not, can be
/// in it, so only those included windows can cover one another. Each card shows its window's rectangle of that
/// picture through `contentsRect`; nothing is copied. A window is cut from it when it is drawn, lies within the
/// display, is in the picture, and no other included window lies over it in the window server's front-to-back order
/// (floating windows over each other, an inactive tab in front of its shown tab). A window that is only partly on
/// screen, or in native fullscreen (it lives on its own Space), gets its own still instead.
enum OverviewDisplayCrop {
    struct Window: Equatable {
        /// The window's frame on screen in AppKit global coordinates (origin bottom-left, y up).
        let frame: CGRect
        var isNativeFullscreen = false
        /// Drawn as a card. An inactive tab is not: it hides behind its column's shown tab with the column's frame,
        /// so it is never cut out itself (it still covers the shown tab if the window server puts it in front).
        var isDrawn = true
        /// The window-server id, which finds the window in the front-to-back order. Nil: unknown, and the included
        /// windows are checked against each other both ways, as if every one were in front.
        var windowId: UInt32?
        /// In the picture's filter. A window ScreenCaptureKit did not list yet is not in the picture: it is never
        /// cut, and covers nothing in it.
        var isIncluded = true
        /// The app's name, for the log.
        var appName = ""
    }

    enum Source: Equatable {
        /// Fully on this display and covered by nothing in the picture: cut from the display picture.
        case displayPicture
        /// On this display but covered, partly off it, fullscreen or not in the picture: its own full-size still.
        case ownStill
        /// Not drawn on this display: parked off screen, tucked at an edge, or an inactive tab.
        case offDisplay
    }

    /// Why an on-screen window was not cut from the display picture. The raw values are the log's.
    enum Reason: String, CaseIterable, Equatable {
        /// Partly off the display.
        case off
        case fullscreen
        /// Not in the picture: ScreenCaptureKit's list did not have it yet, or the window server does not list it
        /// on screen.
        case unlisted
        /// An inactive tab (a managed window not drawn as a card) lies over it.
        case tab
        /// Another window in the picture lies over it.
        case overlap
    }

    struct Rejection: Equatable {
        let reason: Reason
        /// What lies over it: an app's name, or `display` for `off`.
        var by: String?
        var byFrame: CGRect?
    }

    enum Verdict: Equatable {
        case displayPicture
        case offDisplay
        case ownStill(Rejection)

        var source: Source {
            switch self {
            case .displayPicture: .displayPicture
            case .offDisplay: .offDisplay
            case .ownStill: .ownStill
            }
        }

        var rejection: Rejection? {
            if case let .ownStill(rejection) = self { return rejection }
            return nil
        }
    }

    /// Overlaps and edge slivers thinner than this (points) are ignored: a window parked at the screen edge keeps a
    /// one-point strip on screen, and neighbouring tiles may share an edge.
    static let tolerance: CGFloat = 2

    static func sources(
        for windows: [Window],
        displayFrame: CGRect,
        frontToBack: [UInt32] = []
    ) -> [Source] {
        verdicts(for: windows, displayFrame: displayFrame, frontToBack: frontToBack).map(\.source)
    }

    /// The verdict for each window's opening picture, in the order given.
    ///
    /// `frontToBack` is the window server's on-screen window ids, front to back. Only included windows are in the
    /// picture, so a window is cut when no included window above it overlaps it by more than `tolerance`. Tiles
    /// separated by the strip's gaps never overlap; a window parked at the screen edge shows less than `tolerance` and
    /// is off the display. Without an order (the list could not be read, or a window's id is unknown) the included
    /// windows on the display are checked against each other both ways.
    static func verdicts(
        for windows: [Window],
        displayFrame: CGRect,
        frontToBack: [UInt32] = []
    ) -> [Verdict] {
        let onDisplay = windows.map { $0.isDrawn && isOnDisplay($0.frame, displayFrame: displayFrame) }
        var included: [UInt32: Int] = [:]
        for (index, window) in windows.enumerated() where window.isIncluded {
            if let id = window.windowId, included[id] == nil { included[id] = index }
        }
        var position: [UInt32: Int] = [:]
        for (index, id) in frontToBack.enumerated() where position[id] == nil {
            position[id] = index
        }
        return windows.indices.map { index in
            guard onDisplay[index] else { return .offDisplay }
            let window = windows[index]
            guard !window.isNativeFullscreen else { return .ownStill(Rejection(reason: .fullscreen)) }
            guard displayFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(window.frame) else {
                return .ownStill(Rejection(reason: .off, by: "display", byFrame: displayFrame))
            }
            guard window.isIncluded else { return .ownStill(Rejection(reason: .unlisted)) }
            guard !frontToBack.isEmpty, let id = window.windowId else {
                for other in windows.indices where other != index && onDisplay[other] && windows[other].isIncluded {
                    if overlaps(window.frame, windows[other].frame) {
                        return .ownStill(Rejection(
                            reason: .overlap, by: windows[other].appName, byFrame: windows[other].frame
                        ))
                    }
                }
                return .displayPicture
            }
            guard let front = position[id] else { return .ownStill(Rejection(reason: .unlisted)) }
            for aboveId in frontToBack[..<front] {
                guard let other = included[aboveId], other != index,
                      overlaps(window.frame, windows[other].frame)
                else { continue }
                return .ownStill(Rejection(
                    reason: windows[other].isDrawn ? .overlap : .tab,
                    by: windows[other].appName,
                    byFrame: windows[other].frame
                ))
            }
            return .displayPicture
        }
    }

    /// The on-screen window ids in `CGWindowListCopyWindowInfo` order (front to back). Nothing else is read.
    static func frontToBack(from list: [[String: Any]]) -> [UInt32] {
        list.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
    }

    // MARK: Log

    /// `off:2,tab:1,overlap:5`: how many on-screen windows went to stills for each reason, in `Reason`
    /// order, zero counts left out. Nil when none did.
    static func reasonCounts(_ rejections: [Rejection]) -> String? {
        guard !rejections.isEmpty else { return nil }
        return Reason.allCases.compactMap { reason in
            let count = rejections.count(where: { $0.reason == reason })
            return count > 0 ? "\(reason.rawValue):\(count)" : nil
        }.joined(separator: ",")
    }

    /// The rejection worth explaining in the log: the first that is not just a window partly off screen, else the
    /// first.
    static func explained(_ rejections: [(appName: String, frame: CGRect, rejection: Rejection)])
        -> (appName: String, frame: CGRect, rejection: Rejection)?
    {
        rejections.first { $0.rejection.reason != .off } ?? rejections.first
    }

    /// `overview_crop_reject window=Claude reason=overlap by=Finder frames=583,6,1148x1076 700,300,400x300`,
    /// in AppKit points. App names only, never window titles.
    static func rejectLine(appName: String, frame: CGRect, rejection: Rejection) -> String {
        "overview_crop_reject window=\(appName.isEmpty ? "-" : appName) reason=\(rejection.reason.rawValue)"
            + " by=\(rejection.by.flatMap { $0.isEmpty ? nil : $0 } ?? "-") frames=\(compact(frame)) \(rejection.byFrame.map(compact) ?? "-")"
    }

    static func compact(_ rect: CGRect) -> String {
        guard !rect.isNull, !rect.isInfinite else { return "-" }
        func whole(_ value: CGFloat) -> Int { value.isFinite ? Int(value.rounded()) : 0 }
        return "\(whole(rect.minX)),\(whole(rect.minY)),\(whole(rect.width))x\(whole(rect.height))"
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

/// Which windows the display picture includes, from the cached ScreenCaptureKit list. Pure, so it is testable.
///
/// Every shown window the list has is included. One it does not have yet (a window opened since the last query) is
/// left out of the picture: it gets its own still, and covers nothing in the picture, so the others are still cut
/// exactly; the list is refreshed for the next open. This replaces a fallback to the whole display without this app,
/// which would let other apps' windows back into the crops.
enum OverviewDisplayFilterPlan {
    struct Plan: Equatable {
        var included: [WindowToken]
        var missing: [WindowToken]
    }

    static func plan(shown: [WindowToken], isListed: (WindowToken) -> Bool) -> Plan {
        var plan = Plan(included: [], missing: [])
        var seen: Set<WindowToken> = []
        for token in shown where seen.insert(token).inserted {
            if isListed(token) { plan.included.append(token) } else { plan.missing.append(token) }
        }
        return plan
    }
}
