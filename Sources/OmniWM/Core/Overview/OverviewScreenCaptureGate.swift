// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import QuartzCore

/// Where Overview is, as far as capturing the screen goes. `opening` starts at the earliest gesture event that may
/// open it (three fingers touching down where a swipe up opens it, or the shortcut) and runs through the zoom.
enum OverviewCapturePhase: String, Equatable {
    case closed
    case opening
    case open
    case closing

    init(_ state: OverviewState, isArming: Bool) {
        switch state {
        case .closed: self = isArming ? .opening : .closed
        case .opening: self = .opening
        case .open: self = .open
        case .closing: self = .closing
        }
    }
}

/// The one rule for capturing the screen: only while Overview is opening, open or closing. With Overview closed the
/// app holds no ScreenCaptureKit stream, runs no capture-list query and takes no picture, so the system's
/// screen-recording indicator is off. Every capture entry point asks `allowsCaptureNow` first.
enum OverviewScreenCaptureGate {
    /// The pure policy.
    static func allowsCapture(in phase: OverviewCapturePhase) -> Bool {
        phase != .closed
    }

    /// How long a touch-down that may open Overview keeps capture allowed when no open follows.
    static let armingLifetime: CFTimeInterval = 0.6

    @MainActor private static var state: OverviewState = .closed
    @MainActor private static var armedUntil: CFTimeInterval = 0
    @MainActor private(set) static var liveStreamCount = 0

    @MainActor static var phase: OverviewCapturePhase {
        OverviewCapturePhase(state, isArming: CACurrentMediaTime() < armedUntil)
    }

    @MainActor static var allowsCaptureNow: Bool {
        allowsCapture(in: phase)
    }

    /// Overview's state changed.
    @MainActor static func noteOverviewState(_ newState: OverviewState) {
        state = newState
        if case .closed = newState { armedUntil = 0 }
    }

    /// The earliest gesture event that may open Overview: capture is allowed for `armingLifetime` from now.
    @MainActor static func arm(now: CFTimeInterval = CACurrentMediaTime()) {
        armedUntil = max(armedUntil, now + armingLifetime)
    }

    @MainActor static func streamStarted() {
        liveStreamCount += 1
    }

    @MainActor static func streamStopped() {
        liveStreamCount = max(0, liveStreamCount - 1)
    }

    /// The line logged when Overview has closed, naming every capture still alive. All zero is the expected value.
    static func leakLine(streams: Int, captureListQueries: Int) -> String {
        "overview_capture_leak streams=\(streams) capture_list_queries=\(captureListQueries)"
    }
}

/// A capture was asked for while Overview is closed.
struct OverviewCaptureRefused: Error {}

/// When on-screen windows last moved, appeared or went away, in `CACurrentMediaTime` seconds. A picture of the
/// display taken before this no longer shows every window where its frame says.
@MainActor
enum OverviewGeometryClock {
    private(set) static var lastChange: CFTimeInterval = 0

    static func noteChange(at time: CFTimeInterval = CACurrentMediaTime()) {
        if time > lastChange { lastChange = time }
    }
}
