// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreMedia
import CoreVideo
import Darwin
import Foundation
import QuartzCore
import ScreenCaptureKit
import Synchronization

/// When on-screen windows last moved, appeared or went away, in `CACurrentMediaTime` seconds. A picture of the
/// display taken before this no longer shows every window where its frame says.
@MainActor
enum OverviewGeometryClock {
    private(set) static var lastChange: CFTimeInterval = 0

    static func noteChange(at time: CFTimeInterval = CACurrentMediaTime()) {
        if time > lastChange { lastChange = time }
    }
}

/// Whether a kept picture of the display can stand in for the windows now. Pure, so the rule is testable.
enum OverviewWarmFrameRule {
    /// How long after windows move the picture must have been taken: the window server needs a frame or two to
    /// composite a move, so a picture right on its heels may still show the old place.
    static let settle: CFTimeInterval = 0.05

    static func isUsable(
        capturedAt: CFTimeInterval,
        lastGeometryChange: CFTimeInterval,
        pictureSize: (width: Int, height: Int),
        expectedSize: (width: Int, height: Int)
    ) -> Bool {
        guard pictureSize.width > 0, pictureSize.height > 0 else { return false }
        // The display changed resolution since the stream started: the picture is the wrong shape.
        guard abs(pictureSize.width - expectedSize.width) <= 2, abs(pictureSize.height - expectedSize.height) <= 2
        else { return false }
        return capturedAt >= lastGeometryChange + settle
    }
}

/// One always-on, low-rate picture of the display Overview opens on, so the zoom's first frame is already sharp.
///
/// A single ScreenCaptureKit stream of the whole display, at native pixels, this app left out, delivering at most
/// `framesPerSecond` and only when something on screen changed. Frames land on a private queue and only the newest is
/// kept, so it costs the main thread nothing between sessions. On open, every window fully on screen and overlapped
/// by nothing is cut from the newest frame through `contentsRect`, provided no window moved since it was taken
/// (`OverviewGeometryClock`); otherwise Overview falls back to the one-off display picture.
///
/// Runs only while tiling is enabled, Screen Recording is granted and Low Power Mode is off. Cost: the stream's
/// three native-size surfaces stay resident (about 95 MB on a 3472x2266 display) and the window server copies the
/// display up to four times a second while it changes, nothing while it is still.
@MainActor
final class OverviewWarmDisplayCapture {
    static let shared = OverviewWarmDisplayCapture()
    static let framesPerSecond = 4
    private static let restartDelay: Duration = .seconds(2)

    struct Frame {
        let picture: OverviewPreviewFrame
        let capturedAt: CFTimeInterval
    }

    private final class Output: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
        private struct Latest: @unchecked Sendable {
            var frame: OverviewPreviewFrame?
            var capturedAt: CFTimeInterval = 0
        }

        private let latest = Mutex(Latest())
        private let onStop: @Sendable () -> Void

        init(onStop: @escaping @Sendable () -> Void) {
            self.onStop = onStop
        }

        func take() -> (OverviewPreviewFrame, CFTimeInterval)? {
            latest.withLock { value in value.frame.map { ($0, value.capturedAt) } }
        }

        func clear() {
            latest.withLock { $0 = Latest() }
        }

        func stream(_: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, sampleBuffer.isValid,
                  let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
                  let metadata = attachments.first,
                  let status = metadata[.status] as? Int, status == SCFrameStatus.complete.rawValue,
                  let pixelBuffer = sampleBuffer.imageBuffer,
                  let frame = OverviewPreviewFrame(pixelBuffer: pixelBuffer)
            else { return }
            let capturedAt = (metadata[.displayTime] as? UInt64).map(Self.seconds(fromHostTime:))
                ?? CACurrentMediaTime()
            latest.withLock { value in
                value.frame = frame
                value.capturedAt = capturedAt
            }
        }

        func stream(_: SCStream, didStopWithError _: any Error) {
            clear()
            onStop()
        }

        private static let timebase: mach_timebase_info_data_t = {
            var info = mach_timebase_info_data_t()
            mach_timebase_info(&info)
            return info
        }()

        static func seconds(fromHostTime hostTime: UInt64) -> CFTimeInterval {
            let nanoseconds = Double(hostTime) * Double(timebase.numer) / Double(max(1, timebase.denom))
            return nanoseconds / 1_000_000_000
        }
    }

    private var wanted = false
    private var displayId: CGDirectDisplayID?
    private var pixelSize = (width: 0, height: 0)
    private var stream: SCStream?
    private var output: Output?
    private var restart: Task<Void, Never>?
    private var lowPowerObserver: NSObjectProtocol?
    private var permissionObserver: UUID?

    private init() {}

    /// Runs the stream on `displayId` at `pixelSize` while `wanted`, stops it otherwise. Cheap to call often.
    func update(wanted: Bool, displayId: CGDirectDisplayID?, pixelSize: (width: Int, height: Int)) {
        observeConditions()
        let active = wanted && displayId != nil && pixelSize.width > 0 && pixelSize.height > 0
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && ScreenCapturePermissionMonitor.shared.isGranted
        let changed = displayId != self.displayId || pixelSize != self.pixelSize
        self.wanted = wanted
        self.displayId = displayId
        self.pixelSize = pixelSize
        if !active || changed { stop() }
        if active, stream == nil { start() }
    }

    /// The newest picture, when it shows the windows where they are now.
    func usableFrame(displayId: CGDirectDisplayID, pixelSize expected: (width: Int, height: Int)) -> Frame? {
        guard displayId == self.displayId, let taken = output?.take() else { return nil }
        let (picture, capturedAt) = taken
        guard OverviewWarmFrameRule.isUsable(
            capturedAt: capturedAt,
            lastGeometryChange: OverviewGeometryClock.lastChange,
            pictureSize: (picture.surface.width, picture.surface.height),
            expectedSize: expected
        ) else { return nil }
        return Frame(picture: picture, capturedAt: capturedAt)
    }

    private func start() {
        guard let displayId, stream == nil else { return }
        guard let filter = PreviewCaptureCoordinator.shared.displayFilter(for: displayId) else {
            // Not in ScreenCaptureKit's list yet: ask for it and try again shortly.
            PreviewCaptureCoordinator.shared.scheduleContentRefresh()
            scheduleRestart()
            return
        }
        let config = SCStreamConfiguration()
        config.width = pixelSize.width
        config.height = pixelSize.height
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.captureDynamicRange = .SDR
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Self.framesPerSecond))
        config.queueDepth = 3
        config.showsCursor = false
        config.capturesAudio = false
        config.captureMicrophone = false
        config.ignoreShadowsDisplay = true
        let output = Output { [weak self] in
            Task { @MainActor in self?.streamStopped() }
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        do {
            try stream.addStreamOutput(
                output,
                type: .screen,
                sampleHandlerQueue: DispatchQueue(label: "app.zmniwm.overview.warm", qos: .utility)
            )
        } catch {
            FallbackFiringRecorder.shared.note(.capture, "overviewWarmStreamOutputException")
            scheduleRestart()
            return
        }
        self.stream = stream
        self.output = output
        stream.startCapture { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                ScreenCapturePermissionMonitor.shared.noteCaptureFailure(error)
                FallbackFiringRecorder.shared.note(.capture, "overviewWarmStreamStartException")
                Log.overview.error("overviewWarmStreamFailed error=\(String(describing: error))")
                self?.streamStopped()
            }
        }
    }

    private func stop() {
        restart?.cancel()
        restart = nil
        output?.clear()
        output = nil
        guard let stream else { return }
        self.stream = nil
        // Kept alive until ScreenCaptureKit has stopped it.
        let id = ObjectIdentifier(stream)
        stopping[id] = stream
        stream.stopCapture { [weak self] _ in
            Task { @MainActor in self?.forgetStopped(id) }
        }
    }

    private var stopping: [ObjectIdentifier: SCStream] = [:]

    private func forgetStopped(_ id: ObjectIdentifier) {
        stopping.removeValue(forKey: id)
    }

    private func streamStopped() {
        stream = nil
        output = nil
        scheduleRestart()
    }

    private func scheduleRestart() {
        guard restart == nil else { return }
        restart = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.restartDelay)
            guard let self, !Task.isCancelled else { return }
            restart = nil
            update(wanted: wanted, displayId: displayId, pixelSize: pixelSize)
        }
    }

    private func observeConditions() {
        if lowPowerObserver == nil {
            lowPowerObserver = NotificationCenter.default.addObserver(
                forName: Notification.Name.NSProcessInfoPowerStateDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.conditionsChanged() }
            }
        }
        if permissionObserver == nil {
            permissionObserver = ScreenCapturePermissionMonitor.shared.addChangeObserver { [weak self] _ in
                self?.conditionsChanged()
            }
        }
    }

    private func conditionsChanged() {
        update(wanted: wanted, displayId: displayId, pixelSize: pixelSize)
    }
}
