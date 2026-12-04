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

/// Why the kept display picture did not serve an open, as logged in the session line's `warm=skip:<reason>`.
enum OverviewWarmSkip: String, Equatable {
    /// Wanted, but the stream is not running (starting, restarting after a failure, or not yet in ScreenCaptureKit's
    /// list).
    case off
    case lowPower = "low_power"
    case noPermission = "no_permission"
    /// Running, but no complete frame has come yet.
    case noFrameYet = "no_frame_yet"
    /// Windows moved after the newest frame was taken, and the stream has not yet had time to deliver a newer one.
    case staleGeometry = "stale_geometry"
    /// The frame is not the display's size (it changed resolution).
    case sizeMismatch = "size_mismatch"
    /// The stream runs on another display than the one Overview opens on.
    case wrongDisplay = "wrong_display"
    /// The strip is moving windows right now.
    case stripMoving = "strip_moving"
    /// Not wanted: tiling or Overview off, Reduce Motion, or services not started.
    case disabled
}

/// Whether a kept picture of the display can stand in for the windows now. Pure, so the rule is testable.
enum OverviewWarmFrameRule {
    /// How long after windows move the picture must have been taken: the window server needs a frame or two to
    /// composite a move, so a picture right on its heels may still show the old place.
    static let settle: CFTimeInterval = 0.05
    /// How long after the last change a stream that delivers only on change has certainly delivered any newer
    /// frame: one frame interval at the stream's rate, plus capture latency. If none came in that time, nothing on
    /// screen changed after the newest frame, so it shows the windows where they are.
    static let quietPeriod: CFTimeInterval = 1.0 / Double(OverviewWarmDisplayCapture.framesPerSecond) + 0.1

    static func isUsable(
        capturedAt: CFTimeInterval,
        lastGeometryChange: CFTimeInterval,
        pictureSize: (width: Int, height: Int),
        expectedSize: (width: Int, height: Int)
    ) -> Bool {
        guard isRightSize(pictureSize, expected: expectedSize) else { return false }
        return capturedAt >= lastGeometryChange + settle
    }

    static func isRightSize(_ pictureSize: (width: Int, height: Int), expected: (width: Int, height: Int)) -> Bool {
        guard pictureSize.width > 0, pictureSize.height > 0 else { return false }
        // The display changed resolution since the stream started: the picture is the wrong shape.
        return abs(pictureSize.width - expected.width) <= 2 && abs(pictureSize.height - expected.height) <= 2
    }

    /// The newest frame shows the windows where they are: it was taken at least `settle` after they last moved, or
    /// the stream has run quietly for `quietPeriod` since they moved (and since it started) without a newer frame.
    ///
    /// The second half matters because the stream delivers only when the screen changes: the frame showing the
    /// windows' final places is composited within a frame or two of the last move, so it is nearly always taken less
    /// than `settle` after it, and with nothing else changing on screen no later frame ever comes. Overview's own
    /// panel is left out of the stream, so a close (which bumps the clock) changes nothing the stream sees either.
    static func showsCurrentGeometry(
        capturedAt: CFTimeInterval,
        lastGeometryChange: CFTimeInterval,
        streamRunningSince: CFTimeInterval,
        now: CFTimeInterval
    ) -> Bool {
        if capturedAt >= lastGeometryChange + settle { return true }
        return now - max(lastGeometryChange, streamRunningSince) >= quietPeriod
    }

    struct Conditions {
        var wanted: Bool
        var animationsEnabled: Bool
        var lowPower: Bool
        var permitted: Bool
        /// The display the stream runs on is the one Overview opens on.
        var sameDisplay: Bool
        /// When the running stream confirmed it started; nil when it is not running.
        var runningSince: CFTimeInterval?
        var stripMoving: Bool
        var picture: (capturedAt: CFTimeInterval, width: Int, height: Int)?
        var expectedSize: (width: Int, height: Int)
        var lastGeometryChange: CFTimeInterval
        var now: CFTimeInterval
    }

    /// Why the kept picture cannot serve an open now, or nil when it can.
    static func skipReason(_ conditions: Conditions) -> OverviewWarmSkip? {
        guard conditions.wanted, conditions.animationsEnabled else { return .disabled }
        guard !conditions.lowPower else { return .lowPower }
        guard conditions.permitted else { return .noPermission }
        guard conditions.sameDisplay else { return .wrongDisplay }
        guard let runningSince = conditions.runningSince else { return .off }
        guard !conditions.stripMoving else { return .stripMoving }
        guard let picture = conditions.picture else { return .noFrameYet }
        guard isRightSize((picture.width, picture.height), expected: conditions.expectedSize) else {
            return .sizeMismatch
        }
        guard showsCurrentGeometry(
            capturedAt: picture.capturedAt,
            lastGeometryChange: conditions.lastGeometryChange,
            streamRunningSince: runningSince,
            now: conditions.now
        ) else { return .staleGeometry }
        return nil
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
    nonisolated static let framesPerSecond = 4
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
        private let onStop: @Sendable (String) -> Void

        init(onStop: @escaping @Sendable (String) -> Void) {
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

        func stream(_: SCStream, didStopWithError error: any Error) {
            clear()
            onStop(String(describing: error))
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
    /// When the running stream confirmed it started.
    private var runningSince: CFTimeInterval?
    /// The last failure logged, so a stream that keeps failing the same way logs it once.
    private var lastLoggedFailure: String?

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
        if !active || changed {
            stop(reason: changed ? "display_changed" : Self.inactiveReason(wanted: wanted))
        }
        if active, stream == nil { start() }
    }

    /// The newest picture, when it shows the windows where they are now, or why it cannot serve.
    func frame(
        displayId: CGDirectDisplayID,
        pixelSize expected: (width: Int, height: Int),
        animationsEnabled: Bool,
        stripMoving: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) -> (frame: Frame?, skip: OverviewWarmSkip?) {
        let taken = displayId == self.displayId ? output?.take() : nil
        let skip = OverviewWarmFrameRule.skipReason(.init(
            wanted: wanted,
            animationsEnabled: animationsEnabled,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            permitted: ScreenCapturePermissionMonitor.shared.isGranted,
            sameDisplay: displayId == self.displayId,
            runningSince: stream == nil ? nil : runningSince,
            stripMoving: stripMoving,
            picture: taken.map { ($0.1, $0.0.surface.width, $0.0.surface.height) },
            expectedSize: expected,
            lastGeometryChange: OverviewGeometryClock.lastChange,
            now: now
        ))
        guard skip == nil, let (picture, capturedAt) = taken else { return (nil, skip ?? .noFrameYet) }
        return (Frame(picture: picture, capturedAt: capturedAt), nil)
    }

    private func start() {
        guard let displayId, stream == nil else { return }
        guard let filter = PreviewCaptureCoordinator.shared.displayFilter(for: displayId) else {
            logFailure("no_capture_target")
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
        let output = Output { [weak self] error in
            Task { @MainActor in self?.streamStopped(error: error) }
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
            logFailure(String(describing: error))
            scheduleRestart()
            return
        }
        self.stream = stream
        self.output = output
        runningSince = nil
        let size = pixelSize
        let started = ObjectIdentifier(stream)
        stream.startCapture { [weak self] error in
            Task { @MainActor in
                guard let self, let current = self.stream, ObjectIdentifier(current) == started else { return }
                guard let error else {
                    self.runningSince = CACurrentMediaTime()
                    self.lastLoggedFailure = nil
                    Log.overview.notice("overview_warm start display=\(displayId) size=\(size.width)x\(size.height)")
                    return
                }
                ScreenCapturePermissionMonitor.shared.noteCaptureFailure(error)
                FallbackFiringRecorder.shared.note(.capture, "overviewWarmStreamStartException")
                self.logFailure(String(describing: error))
                self.streamStopped(error: nil)
            }
        }
    }

    private func stop(reason: String) {
        restart?.cancel()
        restart = nil
        output?.clear()
        output = nil
        guard let stream else { return }
        self.stream = nil
        if runningSince != nil { Log.overview.notice("overview_warm stop reason=\(reason)") }
        runningSince = nil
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

    private func streamStopped(error: String?) {
        if let error { logFailure(error) }
        stream = nil
        output = nil
        runningSince = nil
        scheduleRestart()
    }

    /// Logs a failure once, until the stream starts again or fails differently.
    private func logFailure(_ error: String) {
        guard error != lastLoggedFailure else { return }
        lastLoggedFailure = error
        Log.overview.notice("overview_warm failed error=\(error)")
    }

    private static func inactiveReason(wanted: Bool) -> String {
        if !wanted { return "disabled" }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return "low_power" }
        if !ScreenCapturePermissionMonitor.shared.isGranted { return "no_permission" }
        return "no_display"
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
