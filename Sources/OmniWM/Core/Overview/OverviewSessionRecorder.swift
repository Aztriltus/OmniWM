// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import os
import QuartzCore

/// Signpost intervals for Instruments: open, close, each finger-tracked frame and each hypothetical-arrangement solve.
enum OverviewSignposts {
    private static let signposter = OSSignposter(subsystem: "com.zacheryng.ZmniWM", category: "Overview")

    enum Kind {
        case open, close, solve, stills
    }

    struct Interval {
        fileprivate let state: OSSignpostIntervalState
        fileprivate let kind: Kind
    }

    static func beginOpen() -> Interval {
        Interval(state: signposter.beginInterval("Open"), kind: .open)
    }

    static func beginSolve() -> Interval {
        Interval(state: signposter.beginInterval("Solve"), kind: .solve)
    }

    static func beginStills(count: Int) -> Interval {
        Interval(state: signposter.beginInterval("Stills", "\(count) windows"), kind: .stills)
    }

    static func trackedFrame() {
        signposter.emitEvent("TrackedFrame")
    }

    static func end(_ interval: Interval) {
        switch interval.kind {
        case .open: signposter.endInterval("Open", interval.state)
        case .close: signposter.endInterval("Close", interval.state)
        case .solve: signposter.endInterval("Solve", interval.state)
        case .stills: signposter.endInterval("Stills", interval.state)
        }
    }
}

/// Fixed-capacity sample store with nearest-rank percentiles. No allocation after `init`.
struct OverviewSampleBuffer {
    private var samples: [Double]
    private var scratch: [Double]
    private(set) var count = 0
    private(set) var dropped = 0

    init(capacity: Int) {
        samples = Array(repeating: 0, count: max(1, capacity))
        scratch = samples
    }

    mutating func append(_ value: Double) {
        guard value.isFinite else { return }
        guard count < samples.count else {
            dropped += 1
            return
        }
        samples[count] = value
        count += 1
    }

    mutating func removeAll() {
        count = 0
        dropped = 0
    }

    var maximum: Double? {
        count == 0 ? nil : samples[0 ..< count].max()
    }

    /// Nearest-rank percentile: the smallest sample with at least `percentile` of all samples at or below it.
    mutating func percentile(_ percentile: Double) -> Double? {
        guard count > 0 else { return nil }
        for index in 0 ..< count { scratch[index] = samples[index] }
        scratch[0 ..< count].sort()
        let rank = Int((min(100, max(0, percentile)) / 100 * Double(count)).rounded(.up))
        return scratch[max(0, min(count - 1, rank - 1))]
    }

    func count(over limit: Double) -> Int {
        var result = 0
        for index in 0 ..< count where samples[index] > limit { result += 1 }
        return result
    }
}

/// Why no window of a session was cut from the display picture.
enum OverviewCropSkip: String, Equatable {
    /// Reduce Motion: the zoom does not run, so there is nothing to start sharp.
    case animationsOff = "animations_off"
    /// The strip was still moving when Overview began, so frames would not match the picture.
    case stripMoving = "strip_moving"
    case noPermission = "no_permission"
    /// The display or this app was not yet in ScreenCaptureKit's cached list.
    case noCaptureTarget = "no_capture_target"
    /// Every on-screen window was overlapped, partly off screen or fullscreen.
    case noEligibleWindow = "no_eligible_window"
    case captureFailed = "capture_failed"
    /// Overview had closed before the picture came.
    case closedEarly = "closed_early"
    /// Asked for while Overview was closed (`OverviewScreenCaptureGate`).
    case overviewClosed = "overview_closed"
}

/// What one session measured, formatted into its log line.
struct OverviewSessionStats {
    var windowCount = 0
    var displaySize = CGSize.zero
    var refreshRate = 60
    var frames = OverviewSampleBuffer(capacity: 4_096)
    var openFrames = OverviewSampleBuffer(capacity: 2_048)
    var closeFrames = OverviewSampleBuffer(capacity: 2_048)
    var solves = OverviewSampleBuffer(capacity: 1_024)
    /// Frames that took more than twice the budget: the main thread stalled.
    var stallCount = 0
    var stallMilliseconds = 0.0
    /// From the gesture's first event (or the shortcut) to the first full-resolution picture of an on-screen window.
    var firstSharpMilliseconds: Double?
    /// Windows whose opening picture was cut from the display picture.
    var displayCrops = 0
    /// Why none was, when none was.
    var cropSkip: OverviewCropSkip?
    /// How many on-screen windows went to stills for each reason (`OverviewDisplayCrop.reasonCounts`), nil when none.
    var cropRejections: String?
    var stillsMilliseconds: Double?
    var streamsDuringTransition = 0
    var streamsAfterTransition = 0
    /// Where the stalled frames' time went, by main-thread section.
    var attribution = OverviewStallAttribution()
    /// Outermost main-thread section time measured during the transitions.
    var mainMilliseconds = 0.0
    /// How late each display-link callback ran behind the refresh it was for (callback time less `timestamp`).
    var lateness = OverviewSampleBuffer(capacity: 4_096)
    /// Main-thread stacks sampled by the stall watchdog.
    var stallSamples = 0
    /// Event-intake events held back during the transitions, and window-subscription refreshes that waited for them.
    var heldEvents = 0
    var heldSubscriptions = 0

    mutating func reset(windowCount: Int, displaySize: CGSize, refreshRate: Int) {
        frames.removeAll()
        openFrames.removeAll()
        closeFrames.removeAll()
        solves.removeAll()
        stallCount = 0
        stallMilliseconds = 0
        firstSharpMilliseconds = nil
        displayCrops = 0
        cropSkip = nil
        cropRejections = nil
        stillsMilliseconds = nil
        streamsDuringTransition = 0
        streamsAfterTransition = 0
        attribution.reset()
        mainMilliseconds = 0
        lateness.removeAll()
        stallSamples = 0
        heldEvents = 0
        heldSubscriptions = 0
        self.windowCount = windowCount
        self.displaySize = displaySize
        self.refreshRate = max(1, refreshRate)
    }

    var budgetMilliseconds: Double {
        OverviewSessionRecorder.frameBudgetMilliseconds(refreshRate: refreshRate)
    }

    /// One frame gap of the open or close transition. Allocation-free. Returns whether it was a stall.
    @discardableResult
    mutating func record(gap: Double, closing: Bool) -> Bool {
        frames.append(gap)
        if closing { closeFrames.append(gap) } else { openFrames.append(gap) }
        guard Self.isStall(gap: gap, budget: budgetMilliseconds) else { return false }
        stallCount += 1
        stallMilliseconds += gap
        return true
    }

    /// A frame that took more than two budgets.
    static func isStall(gap: Double, budget: Double) -> Bool {
        gap > budget * 2
    }

    /// How late a display-link callback ran, in milliseconds: the time it ran less the refresh `timestamp` it
    /// carries. This is not the gap between frames: a callback can run late every time while the timestamps still
    /// advance one refresh at a time, and the gaps (`frames`) come only from the timestamps.
    static func lateness(timestamp: Double, callbackAt: Double) -> Double {
        max(0, callbackAt - timestamp) * 1000
    }
}

/// Measures every Overview session and writes one line to the log when it closes. Always on and cheap: frame times
/// go into preallocated buffers, and the line is formatted once per session.
///
/// Frames are counted only while the open or close transition runs (`transitionChanged`), however the display link
/// behaves around it. The line goes to `sink`, which is the app's log; tests pass their own so their made-up
/// sessions never reach the log the owner reads.
@MainActor
final class OverviewSessionRecorder {
    @MainActor
    private final class FrameClock: NSObject {
        weak var recorder: OverviewSessionRecorder?
        var link: CADisplayLink?
        /// The display the kept link belongs to and the rate it asks for.
        var displayId: CGDirectDisplayID?
        var rate: Float = 0

        @objc func tick(_ link: CADisplayLink) {
            recorder?.frame(at: link.timestamp, callbackAt: CACurrentMediaTime())
            recorder?.onFrame?()
        }
    }

    /// Runs on every tick of the frame clock, after it is measured: work that belongs inside the tracked frame (a
    /// display picture that has just arrived).
    var onFrame: (@MainActor () -> Void)?

    typealias Sink = @MainActor (String) -> Void

    private let clock = FrameClock()
    private let sink: Sink
    let profiler: OverviewMainThreadProfiler
    private var stats = OverviewSessionStats()
    private var lastFrameTime: CFTimeInterval?
    private var beganAt: CFTimeInterval = 0
    private var openInterval: OverviewSignposts.Interval?
    private(set) var isInTransition = false
    /// When the transition being timed began (or last changed direction).
    private var transitionStartedAt: CFTimeInterval = 0
    private var overranTransition = false
    /// The transition being timed is the zoom back.
    private(set) var isClosing = false
    private(set) var lastLine: String?

    /// Samples the main thread's stack during stalls. Only the app's own recorder has one; tests get none.
    private let watchdog: OverviewStallWatchdog?

    init(
        sink: @escaping Sink = { Log.overview.notice($0) },
        profiler: OverviewMainThreadProfiler = .shared,
        watchdog: OverviewStallWatchdog? = nil
    ) {
        self.sink = sink
        self.profiler = profiler
        self.watchdog = watchdog
    }

    isolated deinit {
        clock.link?.invalidate()
    }

    func begin(windowCount: Int, displaySize: CGSize, refreshRate: Int, at time: CFTimeInterval = CACurrentMediaTime()) {
        stats.reset(windowCount: windowCount, displaySize: displaySize, refreshRate: refreshRate)
        // The profiler may already be running: the session starts it before the snapshot, so that is timed too.
        if !profiler.isActive { profiler.begin() }
        watchdog?.beginSession()
        // The open's transition may already have started the watchdog with the last session's refresh rate.
        watchdog?.updateBudget(seconds: stats.budgetMilliseconds / 1000)
        lastFrameTime = nil
        beganAt = time
        openInterval = OverviewSignposts.beginOpen()
    }

    /// The open or close transition started, changed direction or ended. Frame gaps are measured only inside one, and
    /// never across the edge of one.
    func transitionChanged(active: Bool, closing: Bool) {
        if active != isInTransition || closing != isClosing { lastFrameTime = nil }
        if active, !isInTransition || closing != isClosing {
            transitionStartedAt = CACurrentMediaTime()
            overranTransition = false
            watchdog?.transitionBegan(closing: closing, budgetSeconds: stats.budgetMilliseconds / 1000)
        } else if !active, isInTransition {
            watchdog?.transitionEnded()
        }
        isInTransition = active
        isClosing = closing
        profiler.isInTransition = active
        if !active, let openInterval {
            OverviewSignposts.end(openInterval)
            self.openInterval = nil
        }
    }

    /// Times every display refresh of `screen` while it runs. A late callback means the main thread missed the frame.
    /// The link asks for the display's full rate: left to itself, a ProMotion display may tick an idle app's link at
    /// 60 Hz and every frame would read as a missed one.
    ///
    /// The link is made once per display and kept, paused, between transitions: a transition only unpauses it, so
    /// no display link is created (and registered with the window server) on the first frame of an open.
    func startFrameClock(on screen: NSScreen?) {
        guard let screen else { return }
        let rate = Float(max(60, screen.maximumFramesPerSecond))
        if let link = clock.link, clock.displayId == screen.displayId, clock.rate == rate {
            guard link.isPaused else { return }
            lastFrameTime = nil
            link.isPaused = false
            return
        }
        clock.link?.invalidate()
        clock.recorder = self
        let link = screen.displayLink(target: clock, selector: #selector(FrameClock.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        link.add(to: .main, forMode: .common)
        clock.link = link
        clock.displayId = screen.displayId
        clock.rate = rate
        lastFrameTime = nil
    }

    /// Pauses the kept link; it costs nothing while paused.
    func stopFrameClock() {
        clock.link?.isPaused = true
        lastFrameTime = nil
    }

    var isFrameClockRunning: Bool {
        clock.link.map { !$0.isPaused } ?? false
    }

    /// Prepares the link for `screen` ahead of the first open (at prewarm), paused.
    func prepareFrameClock(on screen: NSScreen?) {
        startFrameClock(on: screen)
        stopFrameClock()
    }

    /// One display refresh, from the link's `timestamp`; `callbackAt` is when the callback ran. Counted only inside
    /// a transition.
    func frame(at time: CFTimeInterval, callbackAt: CFTimeInterval? = nil) {
        guard isInTransition else { return }
        // A transition that never ends must not keep the frame clock polling: it stops after the timeout, once.
        if OverviewStallWatchdogGate.hasOverrun(
            transitionStart: transitionStartedAt, now: callbackAt ?? CACurrentMediaTime()
        ) {
            if !overranTransition {
                overranTransition = true
                Log.overview.error("overview frame clock stopped: a transition ran past 3 s")
            }
            stopFrameClock()
            watchdog?.transitionEnded()
            return
        }
        watchdog?.beat(at: callbackAt ?? CACurrentMediaTime())
        profiler.measure(.recorder) {
            if let callbackAt {
                stats.lateness.append(OverviewSessionStats.lateness(timestamp: time, callbackAt: callbackAt))
            }
            OverviewSignposts.trackedFrame()
            if let lastFrameTime, time > lastFrameTime {
                let gap = (time - lastFrameTime) * 1000
                // A pause longer than half a second is the fingers resting, not a dropped frame.
                if gap < 500, stats.record(gap: gap, closing: isClosing) {
                    // Attributed now, while the sections that overlapped it are still in the ring.
                    stats.attribution.attribute(
                        start: lastFrameTime,
                        end: time,
                        budget: stats.budgetMilliseconds / 1000,
                        log: profiler.log
                    )
                }
            }
            lastFrameTime = time
        }
    }

    func solve(milliseconds: Double) {
        stats.solves.append(milliseconds)
    }

    func stills(milliseconds: Double) {
        if stats.stillsMilliseconds == nil { stats.stillsMilliseconds = milliseconds }
    }

    /// A full-resolution picture of an on-screen window is in place. Only the first one of the session counts.
    func sharpContentAvailable(at time: CFTimeInterval = CACurrentMediaTime()) {
        guard stats.firstSharpMilliseconds == nil else { return }
        stats.firstSharpMilliseconds = max(0, time - beganAt) * 1000
    }

    func displayCrops(_ count: Int) {
        stats.displayCrops = count
        if count > 0 { stats.cropSkip = nil }
    }

    /// Why the on-screen windows not cut from the display picture went to stills, as counts per reason.
    func displayCropRejections(_ counts: String?) {
        stats.cropRejections = counts
    }

    /// No window will be cut from the display picture, for `reason`. The first reason of a session is kept.
    func displayCropsSkipped(_ reason: OverviewCropSkip) {
        stats.displayCrops = 0
        if stats.cropSkip == nil { stats.cropSkip = reason }
    }

    /// What the transition quiet period held back while a transition ran (`IntakeQuietPeriod`,
    /// `WindowSubscriptionRefreshGate`).
    func heldDuringTransitions(events: Int, subscriptions: Int) {
        stats.heldEvents += max(0, events)
        stats.heldSubscriptions += max(0, subscriptions)
    }

    func streamStarted(duringTransition: Bool) {
        if duringTransition {
            stats.streamsDuringTransition += 1
        } else {
            stats.streamsAfterTransition += 1
        }
    }

    func end() {
        stopFrameClock()
        transitionChanged(active: false, closing: false)
        stats.mainMilliseconds = profiler.transitionMilliseconds
        profiler.end()
        let samples = watchdog?.takeSamples() ?? []
        stats.stallSamples = samples.count
        let line = Self.line(&stats)
        lastLine = line
        sink(line)
        for stall in OverviewStallReport.lines(samples) {
            sink(stall)
        }
    }

    nonisolated static func frameBudgetMilliseconds(refreshRate: Int) -> Double {
        1000 / Double(max(1, refreshRate))
    }

    /// `overview windows=10 display=3456x2234@120 frames=82 p50=8.3ms p95=8.4ms max=12.5ms over=1 budget=8.3ms
    /// open_p95=8.4ms open_max=9.1ms close_p95=8.4ms close_max=12.5ms stalls=0 stall_ms=0ms first_sharp=38ms
    /// crops=3 crop_skip=- crop_reject=off:1 stills=61ms streams_during=0 streams_after=10 solves=0 solve_p50=- solve_max=-
    /// stall_top=- main_ms=14ms unattributed_ms=0ms late_p95=0.4ms late_max=1.1ms stall_samples=0 held_events=0
    /// held_subscriptions=0`
    /// `no_eligible_window(off:2,overlap:1,foreign:3)`: the reason no window was cut, with the counts per reason when
    /// it was that every on-screen window was turned down.
    static func cropSkipField(_ stats: OverviewSessionStats) -> String {
        guard let skip = stats.cropSkip else { return "-" }
        guard skip == .noEligibleWindow, let counts = stats.cropRejections else { return skip.rawValue }
        return "\(skip.rawValue)(\(counts))"
    }

    static func line(_ stats: inout OverviewSessionStats) -> String {
        let budget = stats.budgetMilliseconds
        // A frame is over budget when it took longer than one refresh plus a quarter, so timer jitter is not counted.
        let over = stats.frames.count(over: budget * 1.25)
        return "overview windows=\(stats.windowCount)"
            + " display=\(Int(stats.displaySize.width))x\(Int(stats.displaySize.height))@\(stats.refreshRate)"
            + " frames=\(stats.frames.count)"
            + " p50=\(milliseconds(stats.frames.percentile(50)))"
            + " p95=\(milliseconds(stats.frames.percentile(95)))"
            + " max=\(milliseconds(stats.frames.maximum))"
            + " over=\(over)"
            + " budget=\(milliseconds(budget))"
            + " open_p95=\(milliseconds(stats.openFrames.percentile(95)))"
            + " open_max=\(milliseconds(stats.openFrames.maximum))"
            + " close_p95=\(milliseconds(stats.closeFrames.percentile(95)))"
            + " close_max=\(milliseconds(stats.closeFrames.maximum))"
            + " stalls=\(stats.stallCount)"
            + " stall_ms=\(Int(stats.stallMilliseconds.rounded()))ms"
            + " first_sharp=\(wholeMilliseconds(stats.firstSharpMilliseconds))"
            + " crops=\(stats.displayCrops)"
            + " crop_skip=\(cropSkipField(stats))"
            + " crop_reject=\(stats.cropRejections ?? "-")"
            + " stills=\(wholeMilliseconds(stats.stillsMilliseconds))"
            + " streams_during=\(stats.streamsDuringTransition)"
            + " streams_after=\(stats.streamsAfterTransition)"
            + " solves=\(stats.solves.count)"
            + " solve_p50=\(milliseconds(stats.solves.percentile(50)))"
            + " solve_max=\(milliseconds(stats.solves.maximum))"
            + " stall_top=\(stats.attribution.topField())"
            + " main_ms=\(Int(stats.mainMilliseconds.rounded()))ms"
            + " unattributed_ms=\(Int(stats.attribution.unattributedMilliseconds.rounded()))ms"
            + " late_p95=\(milliseconds(stats.lateness.percentile(95)))"
            + " late_max=\(milliseconds(stats.lateness.maximum))"
            + " stall_samples=\(stats.stallSamples)"
            + " held_events=\(stats.heldEvents)"
            + " held_subscriptions=\(stats.heldSubscriptions)"
    }

    private static func milliseconds(_ value: Double?) -> String {
        guard let value else { return "-" }
        return String(format: "%.1fms", value)
    }

    private static func wholeMilliseconds(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))ms" } ?? "-"
    }
}
