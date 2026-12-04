// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreMedia
import Foundation
import os
import QuartzCore
import ScreenCaptureKit

/// One picture of the whole display, taken the moment Overview begins, that every on-screen card is cut from.
///
/// ScreenCaptureKit's display screenshot: public, captured and scaled on the GPU off the main thread, returned as an
/// IOSurface the cards share through `contentsRect`, and filtered to include only the windows shown as cards, so no
/// other app's window (an invisible always-on-top utility window, a banner) and none of this app's panels can be in it
/// whenever it lands. The request goes out synchronously from
/// the gesture's first event, before Overview's panel exists. The SkyLight backing-store capture used for the
/// wallpaper is synchronous on the main thread, per window, and returns CGImages that would need a copy into a
/// surface, which is the cost this replaces. Shadows are left out so no window's shadow falls into a neighbour's crop.
@MainActor
enum OverviewDisplayCapture {
    typealias Completion = @MainActor @Sendable (OverviewPreviewFrame?) -> Void

    enum Request: Equatable {
        /// Asked for; the picture will hold these windows (and nothing else).
        case requested(included: Set<WindowToken>)
        case skipped(OverviewCropSkip)

        var skip: OverviewCropSkip? {
            if case let .skipped(skip) = self { return skip }
            return nil
        }
    }

    /// Requests the picture of `shown` now; `completion` runs on the main actor with it, or nil when no picture could
    /// be taken. Returns why, without calling `completion`, when it cannot be asked for (no permission, or the display
    /// or none of the windows yet known to ScreenCaptureKit), so the caller falls back to per-window stills.
    static func capture(
        displayId: CGDirectDisplayID,
        pixelWidth: Int,
        pixelHeight: Int,
        including shown: [WindowToken],
        coordinator: PreviewCaptureCoordinator = .shared,
        completion: @escaping Completion
    ) -> Request {
        guard ScreenCapturePermissionMonitor.shared.isGranted else { return .skipped(.noPermission) }
        guard OverviewScreenCaptureGate.allowsCaptureNow else { return .skipped(.overviewClosed) }
        guard pixelWidth > 0, pixelHeight > 0,
              let target = coordinator.displayFilter(for: displayId, including: shown)
        else {
            coordinator.scheduleContentRefresh()
            return .skipped(.noCaptureTarget)
        }
        let filter = target.filter
        let config = SCStreamConfiguration()
        config.width = pixelWidth
        config.height = pixelHeight
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.captureDynamicRange = .SDR
        config.showsCursor = false
        // The included windows' shadows stay out, so a crop holds exactly its window and no neighbour's shadow.
        config.ignoreShadowsDisplay = true
        let delivery = OverviewCaptureDelivery { frame, failure in
            if frame == nil {
                FallbackFiringRecorder.shared.note(.capture, "overviewDisplayPictureFailed")
                Log.overview.error("overviewDisplayPictureFailed error=\(failure ?? "no picture in the sample")")
                if failure != nil { coordinator.scheduleContentRefresh() }
            }
            completion(frame)
        }
        OverviewCaptureDelivery.track(delivery)
        SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config) { buffer, error in
            let frame = buffer?.imageBuffer.flatMap { OverviewPreviewFrame(pixelBuffer: $0) }
            delivery.deposit(frame, failure: error.map { String(describing: $0) })
            // Whichever comes first applies it: the next tracked frame (`drainArrived`, from the frame clock), or this
            // hop to the main queue, for an open that is not finger-tracked.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { delivery.deliverIfArrived() }
            }
        }
        return .requested(included: target.included)
    }

    /// Asks ScreenCaptureKit for the display and app list now (off the main thread), when the picture could not be
    /// asked for because the display or this app was not listed yet, so the open that follows the touch-down can.
    static func prepareCaptureTarget(coordinator: PreviewCaptureCoordinator = .shared) {
        Task { @MainActor in _ = await coordinator.refreshContent() }
    }
}

/// A display picture on its way from ScreenCaptureKit's thread to the cards. The picture is left here as it arrives;
/// the frame clock's next tick (on the main thread, inside the tracked frame) takes it, so it does not wait in the main
/// queue behind other work. The main-queue hop that follows is the fallback when no frame is being tracked.
final class OverviewCaptureDelivery: @unchecked Sendable {
    typealias Completion = @MainActor (OverviewPreviewFrame?, String?) -> Void

    private enum State {
        case waiting
        case arrived(OverviewPreviewFrame?, String?)
        case delivered
    }

    private let state = OSAllocatedUnfairLock<State>(initialState: .waiting)
    private let completion: Completion

    @MainActor private static var pending: [OverviewCaptureDelivery] = []

    init(completion: @escaping Completion) {
        self.completion = completion
    }

    @MainActor
    static func track(_ delivery: OverviewCaptureDelivery) {
        pending.append(delivery)
    }

    /// Applies every picture that has arrived. Called from each tick of the frame clock; does nothing (and allocates
    /// nothing) when no picture is on its way.
    @MainActor
    static func drainArrived() {
        guard !pending.isEmpty else { return }
        for delivery in pending { delivery.deliverIfArrived() }
    }

    func deposit(_ frame: OverviewPreviewFrame?, failure: String?) {
        state.withLock { state in
            if case .waiting = state { state = .arrived(frame, failure) }
        }
    }

    @MainActor
    func deliverIfArrived() {
        let arrived = state.withLock { state -> (OverviewPreviewFrame?, String?)? in
            guard case let .arrived(frame, failure) = state else { return nil }
            state = .delivered
            return (frame, failure)
        }
        guard let arrived else { return }
        Self.pending.removeAll { $0 === self }
        completion(arrived.0, arrived.1)
    }
}
