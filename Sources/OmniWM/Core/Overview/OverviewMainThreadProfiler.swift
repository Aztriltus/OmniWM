// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreFoundation
import QuartzCore

/// The main-thread sections timed while Overview is open, named in the log's `stall_top` field.
enum OverviewSection: Int, CaseIterable {
    /// Building the window list (SkyLight frame and title reads included).
    case snapshot
    /// The fit layout and the projection built from it.
    case layoutSolve
    /// Creating or re-binding the Overview panel.
    case panelBuild
    /// Ordering the panel in and making it key.
    case panelShow
    /// Activating this app for keyboard input.
    case activate
    /// Reconciling the card tree with a new layout.
    case layerUpdate
    /// One presented zoom frame: every card's transform and opacity.
    case frameUpdate
    /// Installing the release or close spring on the render server.
    case animationInstall
    /// Putting a picture into a card.
    case picture
    /// Cutting cards out of the display picture.
    case displayCrop
    /// Asking ScreenCaptureKit for the one-off display picture.
    case captureRequest
    /// A one-off still landing.
    case stillDelivery
    /// A stream frame reaching the main actor.
    case streamFrame
    /// Starting, resizing or stopping card streams.
    case streamReconcile
    /// The wallpaper picture.
    case wallpaper
    /// Processing a ScreenCaptureKit shareable-content answer.
    case shareableContent
    /// Getting ready for the zoom back.
    case closePrepare
    /// Tearing the session down once the zoom back lands.
    case closeTeardown
    /// Tab rails, parking fins and other strip surfaces.
    case surfaces
    /// The strip's own display link moving windows.
    case stripTick
    /// Window frames written through Accessibility.
    case axFrameWrite
    /// Core Animation's commit at the end of a run-loop turn (contains AppKit's display pass when it runs there).
    case caCommit
    /// The measuring itself.
    case recorder
    /// Overview's own session setup in `beginOpening`: input monitors, observers, picture planning.
    case sessionSetup
    /// The event intake's drain: mouse, CGS window-server and Accessibility notifications, app activation, hotkeys.
    case eventIntake
    /// Results of Accessibility work coming back from the per-app threads (frame writes finishing, focus, binds).
    case axDelivery
    /// Multitouch frames reaching the main thread: gesture recognition and the finger-tracked zoom inside it.
    case gestureFrame
    /// The event tap waiting synchronously on the main thread for a scroll-wheel decision.
    case scrollTap
    /// A scheduled layout refresh of the strip (relayout, visibility, window removal) and its completion.
    case layoutRefresh
    /// The once-a-second Accessibility permission check (a synchronous call to the system).
    case permissionPoll
    /// Overview's key and pinch monitor and its view's mouse handlers.
    case overviewInput
    /// The zoom's completion arriving from Core Animation and the state change it makes.
    case animationComplete
    /// Delivering the events the intake held back during a transition (normally just after it ends).
    case eventIntakeFlush
    /// The synchronous window-server call that replaces the set of windows the app hears about.
    case windowSubscription
    /// Making the Overview panel key (without activating the app), once the zoom has settled or the swipe committed.
    case panelKey
    /// Ordering the Overview panel in, transparent, at touch-down, before the swipe is recognised.
    case panelOrderIn
    /// A layout refresh reading window frames from the window server (`SLSWindowQueryWindows`) to park or restore
    /// windows. During a transition the frame ledger is used instead, so this should not appear there.
    case layoutFrameRead

    var name: String {
        switch self {
        case .snapshot: "snapshot"
        case .layoutSolve: "layout_solve"
        case .panelBuild: "panel_build"
        case .panelShow: "panel_show"
        case .activate: "activate"
        case .layerUpdate: "layer_update"
        case .frameUpdate: "frame_update"
        case .animationInstall: "animation_install"
        case .picture: "picture"
        case .displayCrop: "display_crop"
        case .captureRequest: "capture_request"
        case .stillDelivery: "still_delivery"
        case .streamFrame: "stream_frame"
        case .streamReconcile: "stream_reconcile"
        case .wallpaper: "wallpaper"
        case .shareableContent: "shareable_content"
        case .closePrepare: "close_prepare"
        case .closeTeardown: "close_teardown"
        case .surfaces: "surfaces"
        case .stripTick: "strip_tick"
        case .axFrameWrite: "ax_frame_write"
        case .caCommit: "ca_commit"
        case .recorder: "recorder"
        case .sessionSetup: "session_setup"
        case .eventIntake: "event_intake"
        case .axDelivery: "ax_delivery"
        case .gestureFrame: "gesture_frame"
        case .scrollTap: "scroll_tap"
        case .layoutRefresh: "layout_refresh"
        case .permissionPoll: "permission_poll"
        case .overviewInput: "overview_input"
        case .animationComplete: "animation_complete"
        case .eventIntakeFlush: "event_intake_flush"
        case .windowSubscription: "window_subscription"
        case .panelKey: "panel_key"
        case .panelOrderIn: "panel_order_in"
        case .layoutFrameRead: "layout_frame_read"
        }
    }
}

/// The last few hundred timed sections, in a ring that never allocates after `init`.
struct OverviewSectionLog {
    static let defaultCapacity = 1_024

    struct Entry: Equatable {
        var section: OverviewSection
        var start: Double
        var end: Double
    }

    private var entries: [Entry]
    private var next = 0
    private(set) var count = 0

    init(capacity: Int) {
        entries = Array(repeating: Entry(section: .recorder, start: 0, end: 0), count: max(1, capacity))
    }

    var capacity: Int {
        entries.count
    }

    mutating func append(_ section: OverviewSection, start: Double, end: Double) {
        entries[next] = Entry(section: section, start: start, end: max(start, end))
        next = (next + 1) % entries.count
        count = min(count + 1, entries.count)
    }

    mutating func removeAll() {
        next = 0
        count = 0
    }

    /// Every kept entry, oldest first.
    func forEach(_ body: (Entry) -> Void) {
        let first = count < entries.count ? 0 : next
        for offset in 0 ..< count {
            body(entries[(first + offset) % entries.count])
        }
    }
}

/// Which sections the stalled frames of a session spent their time in. Pure and allocation-free after `init`.
///
/// A stall is a frame gap longer than two budgets. For each one, every section overlapping the gap adds its overlap
/// to its label (nested sections count for each of their labels). What no section covers, less the one frame budget
/// a gap is allowed anyway, is unattributed: time spent outside every timed section, such as Core Animation's
/// commit outside a run-loop turn, another subsystem, or the system.
struct OverviewStallAttribution {
    private(set) var milliseconds: [Double]
    private(set) var unattributedMilliseconds = 0.0
    private var scratch: [(start: Double, end: Double)]

    init(logCapacity: Int = OverviewSectionLog.defaultCapacity) {
        milliseconds = Array(repeating: 0, count: OverviewSection.allCases.count)
        scratch = Array(repeating: (0, 0), count: max(1, logCapacity))
    }

    mutating func reset() {
        for index in milliseconds.indices { milliseconds[index] = 0 }
        unattributedMilliseconds = 0
    }

    /// Attributes one stalled frame gap from `start` to `end` (seconds), of which `budget` seconds were the frame's
    /// own allowance.
    mutating func attribute(start: Double, end: Double, budget: Double, log: OverviewSectionLog) {
        guard end > start else { return }
        var clipped = 0
        log.forEach { entry in
            let overlapStart = max(start, entry.start)
            let overlapEnd = min(end, entry.end)
            guard overlapEnd > overlapStart else { return }
            milliseconds[entry.section.rawValue] += (overlapEnd - overlapStart) * 1000
            if clipped < scratch.count {
                scratch[clipped] = (overlapStart, overlapEnd)
                clipped += 1
            }
        }
        let covered = Self.unionLength(&scratch, count: clipped)
        unattributedMilliseconds += max(0, (end - start) - budget - covered) * 1000
    }

    /// The labels with the most stalled time, most first; ties go to the label listed first.
    func top(_ limit: Int) -> [(section: OverviewSection, milliseconds: Double)] {
        var ranked: [(section: OverviewSection, milliseconds: Double)] = []
        for section in OverviewSection.allCases where milliseconds[section.rawValue] > 0 {
            ranked.append((section, milliseconds[section.rawValue]))
        }
        ranked.sort { first, second in
            if first.milliseconds != second.milliseconds { return first.milliseconds > second.milliseconds }
            return first.section.rawValue < second.section.rawValue
        }
        return Array(ranked.prefix(max(0, limit)))
    }

    /// `label:12ms,label:4ms,label:1ms`, or `-` when no stall touched a section.
    func topField(_ limit: Int = 3) -> String {
        let top = top(limit)
        guard !top.isEmpty else { return "-" }
        return top.map { "\($0.section.name):\(Int($0.milliseconds.rounded()))ms" }.joined(separator: ",")
    }

    /// The length of the union of the first `count` intervals, sorted in place (insertion sort: a handful of
    /// entries, no allocation).
    static func unionLength(_ intervals: inout [(start: Double, end: Double)], count: Int) -> Double {
        guard count > 0 else { return 0 }
        if count > 1 {
            for index in 1 ..< count {
                let item = intervals[index]
                var position = index - 1
                while position >= 0, intervals[position].start > item.start {
                    intervals[position + 1] = intervals[position]
                    position -= 1
                }
                intervals[position + 1] = item
            }
        }
        var total = 0.0
        var currentStart = intervals[0].start
        var currentEnd = intervals[0].end
        for index in 1 ..< max(1, count) {
            let interval = intervals[index]
            if interval.start > currentEnd {
                total += currentEnd - currentStart
                currentStart = interval.start
                currentEnd = interval.end
            } else {
                currentEnd = max(currentEnd, interval.end)
            }
        }
        return total + (currentEnd - currentStart)
    }
}

/// Times main-thread sections while an Overview session is measured: `measure(.label) { ... }` costs two clock
/// reads and one ring write, and nothing at all when no session is running.
///
/// Core Animation's commit is timed by two run-loop observers placed just before and just after Core Animation's own
/// (order 2,000,000), installed only for the session.
@MainActor
final class OverviewMainThreadProfiler {
    static let shared = OverviewMainThreadProfiler()

    private(set) var log = OverviewSectionLog(capacity: OverviewSectionLog.defaultCapacity)
    private(set) var isActive = false
    /// Sections recorded while this is set count towards `main_ms`.
    var isInTransition = false
    /// Outermost section time recorded inside transitions, in milliseconds.
    private(set) var transitionMilliseconds = 0.0
    private var depth = 0
    private var commitStart: Double?
    private var commitObservers: [CFRunLoopObserver] = []
    private let clock: @MainActor () -> Double

    init(clock: @escaping @MainActor () -> Double = CACurrentMediaTime) {
        self.clock = clock
    }

    /// Starts recording for a session. `observesCommits` installs the Core Animation commit observers.
    func begin(observesCommits: Bool = true) {
        log.removeAll()
        transitionMilliseconds = 0
        depth = 0
        isActive = true
        if observesCommits { installCommitObservers() }
    }

    func end() {
        isActive = false
        isInTransition = false
        depth = 0
        commitStart = nil
        removeCommitObservers()
    }

    @discardableResult
    func measure<T>(_ section: OverviewSection, _ body: () throws -> T) rethrows -> T {
        guard isActive else { return try body() }
        let start = clock()
        depth += 1
        defer {
            depth -= 1
            record(section, start: start, end: clock())
        }
        return try body()
    }

    /// Records a section timed elsewhere.
    func record(_ section: OverviewSection, start: Double, end: Double) {
        guard isActive else { return }
        log.append(section, start: start, end: end)
        if isInTransition, depth == 0 { transitionMilliseconds += max(0, end - start) * 1000 }
    }

    private func installCommitObservers() {
        guard commitObservers.isEmpty else { return }
        let before = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true, 1_999_999
        ) { _, _ in
            MainActor.assumeIsolated { OverviewMainThreadProfiler.shared.commitWillRun() }
        }
        let after = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true, 2_000_001
        ) { _, _ in
            MainActor.assumeIsolated { OverviewMainThreadProfiler.shared.commitDidRun() }
        }
        for observer in [before, after].compactMap(\.self) {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            commitObservers.append(observer)
        }
    }

    private func removeCommitObservers() {
        for observer in commitObservers {
            CFRunLoopObserverInvalidate(observer)
        }
        commitObservers.removeAll()
    }

    private func commitWillRun() {
        guard isActive else { return }
        commitStart = clock()
        depth += 1
    }

    private func commitDidRun() {
        guard isActive, let start = commitStart else { return }
        commitStart = nil
        depth = max(0, depth - 1)
        let end = clock()
        // An empty commit is a few microseconds; keeping those would only push real sections out of the ring.
        guard end - start > 0.000_2 else { return }
        record(.caCommit, start: start, end: end)
    }
}
