// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreMedia
import Foundation
import QuartzCore
import ScreenCaptureKit

/// One picture of the whole display, taken the moment Overview begins, that every on-screen card is cut from.
///
/// ScreenCaptureKit's display screenshot: public, captured and scaled on the GPU off the main thread, returned as an
/// IOSurface the cards share through `contentsRect`, and filtered by application so none of this app's panels
/// (Overview itself, tab rails, edge pictures) can be in it whenever it lands. The request goes out synchronously from
/// the gesture's first event, before Overview's panel exists. The SkyLight backing-store capture used for the
/// wallpaper is synchronous on the main thread, per window, and returns CGImages that would need a copy into a
/// surface, which is the cost this replaces. Shadows are left out so no window's shadow falls into a neighbour's crop.
@MainActor
enum OverviewDisplayCapture {
    typealias Completion = @MainActor @Sendable (OverviewPreviewFrame?) -> Void

    /// Requests the picture now; `completion` runs on the main actor with it, or nil when no picture could be taken.
    /// Returns why, without calling `completion`, when it cannot be asked for (no permission, or the display or this
    /// app not yet known to ScreenCaptureKit), so the caller falls back to per-window stills; nil when requested.
    static func capture(
        displayId: CGDirectDisplayID,
        pixelWidth: Int,
        pixelHeight: Int,
        coordinator: PreviewCaptureCoordinator = .shared,
        completion: @escaping Completion
    ) -> OverviewCropSkip? {
        guard ScreenCapturePermissionMonitor.shared.isGranted else { return .noPermission }
        guard pixelWidth > 0, pixelHeight > 0, let target = coordinator.displayPictureTarget(for: displayId) else {
            coordinator.scheduleContentRefresh()
            return .noCaptureTarget
        }
        let filter = SCContentFilter(
            display: target.display,
            excludingApplications: [target.ownApplication],
            exceptingWindows: []
        )
        let config = SCStreamConfiguration()
        config.width = pixelWidth
        config.height = pixelHeight
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.captureDynamicRange = .SDR
        config.showsCursor = false
        config.ignoreShadowsDisplay = true
        SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config) { buffer, error in
            let frame = buffer?.imageBuffer.flatMap { OverviewPreviewFrame(pixelBuffer: $0) }
            let failure = error.map { String(describing: $0) }
            Task { @MainActor in
                if frame == nil {
                    FallbackFiringRecorder.shared.note(.capture, "overviewDisplayPictureFailed")
                    Log.overview.error("overviewDisplayPictureFailed error=\(failure ?? "no picture in the sample")")
                    if failure != nil { coordinator.scheduleContentRefresh() }
                }
                completion(frame)
            }
        }
        return nil
    }
}
