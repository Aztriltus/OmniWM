// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreMedia
import Foundation
import QuartzCore
import ScreenCaptureKit

/// One-off pictures of single windows: the on-screen windows the display picture cannot serve (overlapped, partly
/// off screen, fullscreen), parked windows with no picture yet, and on the way back the landing windows that have no
/// running stream.
///
/// ScreenCaptureKit's screenshot of a single window: it returns an IOSurface-backed buffer that slots straight into
/// the preview cache and its memory budget, the GPU scales it to the exact size asked for, and it works for windows
/// parked off screen because it reads the window's own content rather than the screen. The SkyLight backing-store
/// capture used for the wallpaper returns a CGImage that would need a CPU copy into an IOSurface, at full size only.
@MainActor
final class OverviewStillCapture {
    typealias Capture = @MainActor (OverviewPreviewRequest) async -> OverviewPreviewFrame?

    private let capture: Capture
    private var generation: UInt64 = 0
    private var tasks: [Task<Void, Never>] = []

    init(capture: @escaping Capture = OverviewStillCapture.screenshot) {
        self.capture = capture
    }

    /// Takes a still for every request, delivering each as it arrives. `completion` runs with the batch's duration
    /// once all have arrived or failed. Batches run side by side; `cancel` stops them all.
    func capture(
        _ requests: [OverviewPreviewRequest],
        deliver: @escaping @MainActor (WindowHandle, OverviewPreviewFrame) -> Void,
        completion: @escaping @MainActor (Double) -> Void
    ) {
        let generation = generation
        guard !requests.isEmpty else {
            completion(0)
            return
        }
        let startedAt = CACurrentMediaTime()
        var remaining = requests.count
        let interval = OverviewSignposts.beginStills(count: requests.count)
        for request in requests {
            tasks.append(Task { @MainActor [weak self, capture] in
                let frame = await capture(request)
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                if let frame, request.token == request.handle.token { deliver(request.handle, frame) }
                remaining -= 1
                guard remaining == 0 else { return }
                OverviewSignposts.end(interval)
                completion((CACurrentMediaTime() - startedAt) * 1000)
            })
        }
    }

    func cancel() {
        generation &+= 1
        for task in tasks { task.cancel() }
        tasks.removeAll()
    }

    static func screenshot(_ request: OverviewPreviewRequest) async -> OverviewPreviewFrame? {
        guard ScreenCapturePermissionMonitor.shared.isGranted, OverviewScreenCaptureGate.allowsCaptureNow,
              let window = await PreviewCaptureCoordinator.shared.window(for: request.token).window
        else { return nil }
        let config = SCStreamConfiguration()
        config.width = request.pixelWidth
        config.height = request.pixelHeight
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.captureDynamicRange = .SDR
        config.showsCursor = false
        config.scalesToFit = true
        config.preservesAspectRatio = true
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        do {
            let buffer = try await SCScreenshotManager.captureSampleBuffer(
                contentFilter: filter,
                configuration: config
            )
            guard let pixelBuffer = buffer.imageBuffer else { return nil }
            return OverviewPreviewFrame(pixelBuffer: pixelBuffer)
        } catch {
            ScreenCapturePermissionMonitor.shared.noteCaptureFailure(error)
            FallbackFiringRecorder.shared.note(.capture, "overviewStillException")
            return nil
        }
    }
}
