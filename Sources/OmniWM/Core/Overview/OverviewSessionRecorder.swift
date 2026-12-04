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
    var stillsMilliseconds: Double?
    var streamsDuringTransition = 0
    var streamsAfterTransition = 0

    mutating func reset(windowCount: Int, displaySize: CGSize, refreshRate: Int) {
        frames.removeAll()
        openFrames.removeAll()
        closeFrames.removeAll()
        solves.removeAll()
        stallCount = 0
        stallMilliseconds = 0
        firstSharpMilliseconds = nil
        displayCrops = 0
        stillsMilliseconds = nil
        streamsDuringTransition = 0
        streamsAfterTransition = 0
        self.windowCount = windowCount
        self.displaySize = displaySize
        self.refreshRate = max(1, refreshRate)
    }

    var budgetMilliseconds: Double {
        OverviewSessionRecorder.frameBudgetMilliseconds(refreshRate: refreshRate)
    }

    /// One frame gap of the open or close transition. Allocation-free.
    mutating func record(gap: Double, closing: Bool) {
        frames.append(gap)
        if closing { closeFrames.append(gap) } else { openFrames.append(gap) }
        if gap > budgetMilliseconds * 2 {
            stallCount += 1
            stallMilliseconds += gap
        }
    }
}

/// Measures every Overview session and writes one line to the log when it closes. Always on and cheap: frame times
/// go into preallocated buffers, and the line is formatted once per session.
@MainActor
final class OverviewSessionRecorder {
    @MainActor
    private final class FrameClock: NSObject {
        weak var recorder: OverviewSessionRecorder?
        var link: CADisplayLink?

        @objc func tick(_ link: CADisplayLink) {
            recorder?.frame(at: link.timestamp)
        }
    }

    private let clock = FrameClock()
    private var stats = OverviewSessionStats()
    private var lastFrameTime: CFTimeInterval?
    private var beganAt: CFTimeInterval = 0
    private var openInterval: OverviewSignposts.Interval?
    /// The transition being timed is the zoom back.
    var isClosing = false
    private(set) var lastLine: String?

    func begin(windowCount: Int, displaySize: CGSize, refreshRate: Int, at time: CFTimeInterval = CACurrentMediaTime()) {
        stats.reset(windowCount: windowCount, displaySize: displaySize, refreshRate: refreshRate)
        lastFrameTime = nil
        beganAt = time
        isClosing = false
        openInterval = OverviewSignposts.beginOpen()
    }

    /// Times every display refresh while the zoom runs, finger-tracked or animated. A late callback means the main
    /// thread missed the frame.
    func startFrameClock(on screen: NSScreen?) {
        guard clock.link == nil, let screen else { return }
        clock.recorder = self
        let link = screen.displayLink(target: clock, selector: #selector(FrameClock.tick(_:)))
        link.add(to: .main, forMode: .common)
        clock.link = link
    }

    func stopFrameClock() {
        clock.link?.invalidate()
        clock.link = nil
        lastFrameTime = nil
    }

    /// One presented frame of the open or close transition, finger-tracked or animated.
    func frame(at time: CFTimeInterval) {
        OverviewSignposts.trackedFrame()
        if let lastFrameTime, time > lastFrameTime {
            let gap = (time - lastFrameTime) * 1000
            // A pause longer than half a second is the fingers resting, not a dropped frame.
            if gap < 500 { stats.record(gap: gap, closing: isClosing) }
        }
        lastFrameTime = time
    }

    func endTransitionSegment() {
        lastFrameTime = nil
        if let openInterval {
            OverviewSignposts.end(openInterval)
            self.openInterval = nil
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
        endTransitionSegment()
        let line = Self.line(&stats)
        lastLine = line
        Log.overview.notice(line)
    }

    nonisolated static func frameBudgetMilliseconds(refreshRate: Int) -> Double {
        1000 / Double(max(1, refreshRate))
    }

    /// `overview windows=10 display=3456x2234@120 frames=82 p50=8.3ms p95=8.4ms max=12.5ms over=1 budget=8.3ms
    /// open_p95=8.4ms open_max=9.1ms close_p95=8.4ms close_max=12.5ms stalls=0 stall_ms=0ms first_sharp=38ms
    /// crops=3 stills=61ms streams_during=0 streams_after=10 solves=0 solve_p50=- solve_max=-`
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
            + " stills=\(wholeMilliseconds(stats.stillsMilliseconds))"
            + " streams_during=\(stats.streamsDuringTransition)"
            + " streams_after=\(stats.streamsAfterTransition)"
            + " solves=\(stats.solves.count)"
            + " solve_p50=\(milliseconds(stats.solves.percentile(50)))"
            + " solve_max=\(milliseconds(stats.solves.maximum))"
    }

    private static func milliseconds(_ value: Double?) -> String {
        guard let value else { return "-" }
        return String(format: "%.1fms", value)
    }

    private static func wholeMilliseconds(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))ms" } ?? "-"
    }
}
