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

    static func beginClose() -> Interval {
        Interval(state: signposter.beginInterval("Close"), kind: .close)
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
    private var frames = OverviewSampleBuffer(capacity: 4_096)
    private var solves = OverviewSampleBuffer(capacity: 1_024)
    private var lastFrameTime: CFTimeInterval?
    private var refreshRate = 60
    private var windowCount = 0
    private var displaySize = CGSize.zero
    private var stillsMilliseconds: Double?
    private var openInterval: OverviewSignposts.Interval?
    private(set) var lastLine: String?

    func begin(windowCount: Int, displaySize: CGSize, refreshRate: Int) {
        frames.removeAll()
        solves.removeAll()
        lastFrameTime = nil
        stillsMilliseconds = nil
        self.windowCount = windowCount
        self.displaySize = displaySize
        self.refreshRate = max(1, refreshRate)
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
            if gap < 500 { frames.append(gap) }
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
        solves.append(milliseconds)
    }

    func stills(milliseconds: Double) {
        stillsMilliseconds = milliseconds
    }

    func end() {
        stopFrameClock()
        endTransitionSegment()
        let line = Self.line(
            windowCount: windowCount, displaySize: displaySize, refreshRate: refreshRate,
            frames: &frames, solves: &solves, stillsMilliseconds: stillsMilliseconds
        )
        lastLine = line
        Log.overview.notice(line)
    }

    static func frameBudgetMilliseconds(refreshRate: Int) -> Double {
        1000 / Double(max(1, refreshRate))
    }

    /// `overview windows=12 display=3840x2160@120 frames=48 p50=8.3ms p95=9.1ms max=16.9ms over=2 budget=8.3ms
    /// solves=5 solve_p50=0.4ms solve_max=0.9ms stills=41ms`
    static func line(
        windowCount: Int,
        displaySize: CGSize,
        refreshRate: Int,
        frames: inout OverviewSampleBuffer,
        solves: inout OverviewSampleBuffer,
        stillsMilliseconds: Double?
    ) -> String {
        let budget = frameBudgetMilliseconds(refreshRate: refreshRate)
        // A frame is over budget when it took longer than one refresh plus a quarter, so timer jitter is not counted.
        let over = frames.count(over: budget * 1.25)
        return "overview windows=\(windowCount)"
            + " display=\(Int(displaySize.width))x\(Int(displaySize.height))@\(refreshRate)"
            + " frames=\(frames.count)"
            + " p50=\(milliseconds(frames.percentile(50)))"
            + " p95=\(milliseconds(frames.percentile(95)))"
            + " max=\(milliseconds(frames.maximum))"
            + " over=\(over)"
            + " budget=\(milliseconds(budget))"
            + " solves=\(solves.count)"
            + " solve_p50=\(milliseconds(solves.percentile(50)))"
            + " solve_max=\(milliseconds(solves.maximum))"
            + " stills=\(stillsMilliseconds.map { "\(Int($0.rounded()))ms" } ?? "-")"
    }

    private static func milliseconds(_ value: Double?) -> String {
        guard let value else { return "-" }
        return String(format: "%.1fms", value)
    }
}
