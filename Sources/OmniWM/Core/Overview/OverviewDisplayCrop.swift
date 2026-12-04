// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Which windows the opening zoom can draw from one picture of the whole display, and where each sits in it. Pure, so
/// the geometry and the overlap rule are testable.
///
/// One display picture taken when Overview begins holds every window on screen exactly as it looks, minus this app's
/// own panels. Each card shows its window's rectangle of that picture through `contentsRect`; nothing is copied. A
/// window is cut from it when nothing else that draws pixels lies over it: no window above it in the window server's
/// front-to-back order, managed or not. A window that is only partly on screen, that something covers, or that is in
/// native fullscreen (it lives on its own Space) would show someone else's pixels, so it gets its own still instead.
enum OverviewDisplayCrop {
    struct Window: Equatable {
        /// The window's frame on screen in AppKit global coordinates (origin bottom-left, y up).
        let frame: CGRect
        var isNativeFullscreen = false
        /// Drawn as a card. An inactive tab is not: it hides behind its column's shown tab with the column's frame,
        /// so it is never cut out itself (it still covers the shown tab if the window server puts it in front).
        var isDrawn = true
        /// The window-server id, which finds the window in the front-to-back order. Nil: unknown, and only the
        /// managed windows are checked against each other, as if every one were in front.
        var windowId: UInt32?
        /// The app's name, for the log.
        var appName = ""
    }

    /// One on-screen window as `CGWindowListCopyWindowInfo` lists it, front to back.
    struct ServerWindow: Equatable {
        let id: UInt32
        let pid: pid_t
        /// The owning process's name (never the window's title).
        var ownerName = ""
        let layer: Int
        var alpha: Double = 1
        /// `kCGWindowSharingState`; `CGWindowSharingType.none` keeps the window out of every capture.
        var sharingState = Int(CGWindowSharingType.readOnly.rawValue)
        /// AppKit global coordinates.
        let frame: CGRect
    }

    enum Source: Equatable {
        /// Fully on this display and covered by nothing: cut from the display picture.
        case displayPicture
        /// On this display but covered, partly off it, or fullscreen: its own full-size still.
        case ownStill
        /// Not drawn on this display: parked off screen, tucked at an edge, or an inactive tab.
        case offDisplay
    }

    /// Why an on-screen window was not cut from the display picture. The raw values are the log's.
    enum Reason: String, CaseIterable, Equatable {
        /// Partly off the display.
        case off
        case fullscreen
        /// The window server does not list it on screen, so the picture may not hold it.
        case unlisted
        /// An inactive tab (a managed window not drawn as a card) lies over it.
        case tab
        /// Another managed window lies over it.
        case overlap
        /// A window the tiler does not manage lies over it: another app's window, a banner, a popover.
        case foreign
    }

    struct Rejection: Equatable {
        let reason: Reason
        /// What lies over it: an app's name, `layer:<n>` when the owner has none, or `display` for `off`.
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

    /// Window-server levels that never draw over a window's content on screen: the Dock, the menu bar and its status
    /// items sit outside the area windows are laid out in. The desktop, wallpaper and desktop widgets are below 0.
    static let ignoredLevels: Set<Int> = [
        Int(CGWindowLevelForKey(.dockWindow)),
        Int(CGWindowLevelForKey(.mainMenuWindow)),
        Int(CGWindowLevelForKey(.statusWindow))
    ]

    static func sources(
        for windows: [Window],
        displayFrame: CGRect,
        serverOrder: [ServerWindow] = [],
        ownProcess: pid_t = 0
    ) -> [Source] {
        verdicts(for: windows, displayFrame: displayFrame, serverOrder: serverOrder, ownProcess: ownProcess)
            .map(\.source)
    }

    /// The verdict for each window's opening picture, in the order given.
    ///
    /// `serverOrder` is every on-screen window front to back, as the window server lists it. Only what is in front
    /// of a window can be in its rectangle of the picture, so a window is cut when no window above it that draws
    /// pixels (`contributesPixels`) overlaps it by more than `tolerance`. This app's windows (`ownProcess`) are left
    /// out of the picture and never count. Tiles separated by the strip's gaps never overlap; a window parked at the
    /// screen edge shows less than `tolerance` and is off the display. Without an order (the list could not be read,
    /// or a window's id is unknown) the managed windows on the display are checked against each other both ways.
    static func verdicts(
        for windows: [Window],
        displayFrame: CGRect,
        serverOrder: [ServerWindow] = [],
        ownProcess: pid_t = 0
    ) -> [Verdict] {
        let onDisplay = windows.map { $0.isDrawn && isOnDisplay($0.frame, displayFrame: displayFrame) }
        var managed: [UInt32: Int] = [:]
        for (index, window) in windows.enumerated() {
            if let id = window.windowId, managed[id] == nil { managed[id] = index }
        }
        var position: [UInt32: Int] = [:]
        for (index, window) in serverOrder.enumerated() where position[window.id] == nil {
            position[window.id] = index
        }
        return windows.indices.map { index in
            guard onDisplay[index] else { return .offDisplay }
            let window = windows[index]
            guard !window.isNativeFullscreen else { return .ownStill(Rejection(reason: .fullscreen)) }
            guard displayFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(window.frame) else {
                return .ownStill(Rejection(reason: .off, by: "display", byFrame: displayFrame))
            }
            guard !serverOrder.isEmpty, let id = window.windowId else {
                for other in windows.indices where other != index && onDisplay[other] {
                    if overlaps(window.frame, windows[other].frame) {
                        return .ownStill(Rejection(
                            reason: .overlap, by: name(windows[other].appName, layer: 0), byFrame: windows[other].frame
                        ))
                    }
                }
                return .displayPicture
            }
            guard let front = position[id] else { return .ownStill(Rejection(reason: .unlisted)) }
            for above in serverOrder[..<front] {
                guard above.pid != ownProcess, contributesPixels(above, displayFrame: displayFrame),
                      overlaps(window.frame, above.frame)
                else { continue }
                if let other = managed[above.id] {
                    return .ownStill(Rejection(
                        reason: windows[other].isDrawn ? .overlap : .tab,
                        by: name(windows[other].appName.isEmpty ? above.ownerName : windows[other].appName, layer: above.layer),
                        byFrame: above.frame
                    ))
                }
                return .ownStill(Rejection(
                    reason: .foreign, by: name(above.ownerName, layer: above.layer), byFrame: above.frame
                ))
            }
            return .displayPicture
        }
    }

    /// Whether a window the server lists can put pixels into the display picture over another window: at a level
    /// from the normal one up to below the cursor, other than the Dock, menu bar and status items; not fully
    /// transparent; not kept out of captures by its app; and not a see-through overlay spread over the whole display
    /// above the windows (menu-bar and screen-recording helpers keep one: if it drew anything, the windows under it
    /// could not be seen at all).
    static func contributesPixels(_ window: ServerWindow, displayFrame: CGRect) -> Bool {
        let normal = Int(CGWindowLevelForKey(.normalWindow))
        guard window.layer >= normal, window.layer < Int(CGWindowLevelForKey(.cursorWindow)),
              !ignoredLevels.contains(window.layer),
              window.alpha > 0.01,
              window.sharingState != Int(CGWindowSharingType.none.rawValue)
        else { return false }
        if window.layer > normal, window.frame.contains(displayFrame.insetBy(dx: tolerance, dy: tolerance)) {
            return false
        }
        return true
    }

    /// The on-screen windows in `CGWindowListCopyWindowInfo` order (front to back), frames in AppKit coordinates.
    /// Entries without an id, owner, level or bounds are dropped. Titles are never read.
    static func serverWindows(
        from list: [[String: Any]],
        toAppKit: (CGRect) -> CGRect = { ScreenCoordinateSpace.toAppKit(rect: $0) }
    ) -> [ServerWindow] {
        list.compactMap { entry in
            guard let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { return nil }
            return ServerWindow(
                id: id,
                pid: pid,
                ownerName: entry[kCGWindowOwnerName as String] as? String ?? "",
                layer: layer,
                alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1,
                sharingState: (entry[kCGWindowSharingState as String] as? NSNumber)?.intValue
                    ?? Int(CGWindowSharingType.readOnly.rawValue),
                frame: toAppKit(frame)
            )
        }
    }

    // MARK: Log

    /// `off:2,overlap:5,tab:1,foreign:3`: how many on-screen windows went to stills for each reason, in `Reason`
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

    /// `overview_crop_reject window=Claude reason=foreign by=Screen Studio frames=583,6,1148x1076 0,0,1736x1133`,
    /// in AppKit points. App names only, never window titles.
    static func rejectLine(appName: String, frame: CGRect, rejection: Rejection) -> String {
        "overview_crop_reject window=\(appName.isEmpty ? "-" : appName) reason=\(rejection.reason.rawValue)"
            + " by=\(rejection.by ?? "-") frames=\(compact(frame)) \(rejection.byFrame.map(compact) ?? "-")"
    }

    static func compact(_ rect: CGRect) -> String {
        guard !rect.isNull, !rect.isInfinite else { return "-" }
        func whole(_ value: CGFloat) -> Int { value.isFinite ? Int(value.rounded()) : 0 }
        return "\(whole(rect.minX)),\(whole(rect.minY)),\(whole(rect.width))x\(whole(rect.height))"
    }

    private static func name(_ appName: String, layer: Int) -> String {
        appName.isEmpty ? "layer:\(layer)" : appName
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
