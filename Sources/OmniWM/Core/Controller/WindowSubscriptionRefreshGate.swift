// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// When the window-server subscription (`SLSRequestNotificationsForWindows`, a synchronous round trip to the window
/// server on the main thread) may be sent. Pure, so the rules are testable.
///
/// The private call replaces the whole set of windows the app hears about, so a call always carries the complete set;
/// what this gate limits is how often it is made:
/// - A window-server event about a window that is not in the set and not being admitted (this app's own panels,
///   another app's menus, tooltips and helper windows) changes nothing and asks for nothing (`concernsSubscription`).
/// - Requests made while one intake drain is delivering its events are gathered into one call at the drain's end.
/// - Requests made while an Overview transition runs wait until it has finished.
struct WindowSubscriptionRefreshGate: Equatable {
    enum Decision: Equatable {
        case submitNow
        case deferred
    }

    private(set) var batchDepth = 0
    private(set) var isQuiet = false
    private(set) var pending = false
    /// Requests that waited for a transition to finish, over the life of this value.
    private(set) var deferredDuringTransitions = 0

    mutating func request() -> Decision {
        guard batchDepth == 0, !isQuiet else {
            if isQuiet, !pending { deferredDuringTransitions += 1 }
            pending = true
            return .deferred
        }
        return .submitNow
    }

    mutating func beginBatch() {
        batchDepth += 1
    }

    /// Returns whether a gathered request should be sent now.
    mutating func endBatch() -> Bool {
        batchDepth = max(0, batchDepth - 1)
        return takePendingIfOpen()
    }

    mutating func beginQuiet() {
        isQuiet = true
    }

    /// Returns whether a request that waited for the transition should be sent now.
    mutating func endQuiet() -> Bool {
        isQuiet = false
        return takePendingIfOpen()
    }

    mutating func reset() {
        batchDepth = 0
        isQuiet = false
        pending = false
    }

    private mutating func takePendingIfOpen() -> Bool {
        guard batchDepth == 0, !isQuiet, pending else { return false }
        pending = false
        return true
    }

    /// Whether a window-server create, destroy or close of a window can change what the app is subscribed to: never
    /// for this app's own windows; otherwise only for a window already in the submitted set, or one the app manages or
    /// is admitting.
    static func concernsSubscription(isOwnWindow: Bool, isSubmitted: Bool, isTrackedOrPrepared: Bool) -> Bool {
        guard !isOwnWindow else { return false }
        return isSubmitted || isTrackedOrPrepared
    }
}
