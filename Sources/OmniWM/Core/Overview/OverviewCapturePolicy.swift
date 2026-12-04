// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// How large and how often each Overview picture is captured. Pure, so the numbers are testable.
///
/// A picture is captured at the size it is drawn times the backing scale, never larger than the window's own pixels,
/// rounded up to a 64-pixel step on its larger side so tiny size changes never restart a capture, and always in the
/// window's own shape. A capture is re-requested only when the
/// drawn size outgrows it (by more than an eighth) or shrinks well below it (to under half), so a zoom or a drag
/// enlargement gets fresh pixels and nothing churns while the pointer moves.
enum OverviewCapturePolicy {
    struct PixelSize: Equatable {
        let width: Int
        let height: Int

        var bytes: Int {
            width * height * 4
        }
    }

    enum Heat: Equatable {
        /// Under the pointer, selected, being dragged, or every window during the open and close zoom: full card
        /// resolution at the display's rate.
        case hot
        /// Everything else at rest: a faded picture under a large icon, so fewer pixels at a low rate.
        case resting
    }

    static let pixelStep = 64
    static let growThreshold = 1.125
    static let shrinkThreshold = 0.5
    static let restingFramesPerSecond = 10
    static let pressuredFramesPerSecond = 5
    /// Pixels per point of a resting card: one, where a hot card gets the display's backing scale. A resting picture
    /// is drawn at 60% strength under the app icon, so on a Retina display it costs a quarter of the pixels unseen.
    static let restingPixelsPerPoint: CGFloat = 1
    static let minimumBudgetBytes = 256 * 1_024 * 1_024
    static let maximumBudgetBytes = 1_024 * 1_024 * 1_024
    /// Screens' worth of full-resolution pictures the budget holds: the on-screen windows at full size during the zoom
    /// plus every parked window at its drawn size, with room for frames in flight.
    static let budgetScreens = 8

    /// The pixel size to request for a picture drawn at `drawnSize` points.
    static func requestedPixels(drawnSize: CGSize, backingScale: CGFloat, windowSize: CGSize) -> PixelSize {
        let scale = max(1, backingScale.isFinite ? backingScale : 1)
        let full = CGSize(
            width: max(1, windowSize.width.isFinite ? windowSize.width : 1) * scale,
            height: max(1, windowSize.height.isFinite ? windowSize.height : 1) * scale
        )
        let drawnWidth = max(1, drawnSize.width.isFinite ? drawnSize.width : 1) * scale
        let drawnHeight = max(1, drawnSize.height.isFinite ? drawnSize.height : 1) * scale
        // One factor for both sides, so the picture has the window's own shape: a picture of another shape is
        // letterboxed by ScreenCaptureKit (`preservesAspectRatio`), and the card would show an empty strip beside it
        // and a jump when the display crop, which always has the window's shape, gives way to it.
        let factor = min(1, max(
            CGFloat(roundedUp(min(full.width, drawnWidth))) / full.width,
            CGFloat(roundedUp(min(full.height, drawnHeight))) / full.height
        ))
        return PixelSize(
            width: max(1, Int((full.width * factor).rounded())),
            height: max(1, Int((full.height * factor).rounded()))
        )
    }

    /// Whether a running capture at `current` must be re-requested to serve `wanted`.
    static func needsReRequest(current: PixelSize, wanted: PixelSize) -> Bool {
        let widthRatio = Double(wanted.width) / Double(max(1, current.width))
        let heightRatio = Double(wanted.height) / Double(max(1, current.height))
        let ratio = max(widthRatio, heightRatio)
        return ratio > growThreshold || ratio < shrinkThreshold
    }

    /// Pixels per point to capture a card of `heat` at on a display of `backingScale`.
    static func pixelsPerPoint(heat: Heat, backingScale: CGFloat) -> CGFloat {
        let scale = max(1, backingScale.isFinite ? backingScale : 1)
        return heat == .hot ? scale : min(scale, restingPixelsPerPoint)
    }

    static func framesPerSecond(heat: Heat, displayRefreshRate: Int, underMemoryPressure: Bool) -> Int {
        let display = max(30, min(240, displayRefreshRate))
        if underMemoryPressure { return heat == .hot ? min(display, 30) : pressuredFramesPerSecond }
        switch heat {
        case .hot: return display
        case .resting: return min(display, restingFramesPerSecond)
        }
    }

    /// Bytes of pictures Overview may keep for a display of `displayPixels`.
    static func budgetBytes(displayPixels: PixelSize) -> Int {
        let (screens, overflow) = displayPixels.bytes.multipliedReportingOverflow(by: budgetScreens)
        guard !overflow else { return maximumBudgetBytes }
        return min(maximumBudgetBytes, max(minimumBudgetBytes, screens))
    }

    private static func roundedUp(_ value: CGFloat) -> Int {
        let pixels = max(1, Int(ceil(value)))
        return (pixels + pixelStep - 1) / pixelStep * pixelStep
    }
}
