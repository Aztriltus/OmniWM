// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// Holds back the event intake's non-urgent work while an Overview open or close transition runs, and hands it back
/// in arrival order once the transition ends. Pure, so the ordering and the cap are testable.
///
/// Urgent events (user input, display changes, sleep and wake, an app quitting, commands waiting for a reply) are
/// delivered at once. Everything else (window-server and Accessibility window events, app activation, Space changes,
/// timers that follow them) waits, so the Space queries, admission and re-subscription they trigger run after the
/// zoom. A period lasts at most `hardCap`; past it the held events are delivered and nothing more is held until the
/// next period begins, so nothing can be starved by a transition that never ends.
struct IntakeQuietPeriod<Event> {
    static var hardCap: TimeInterval {
        1.0
    }

    private(set) var startedAt: TimeInterval?
    private(set) var held: [Event] = []
    /// Events held over the life of this value, for the session log.
    private(set) var heldTotal = 0

    var isActive: Bool {
        startedAt != nil
    }

    /// Starts holding. A period already running keeps its start, so its cap is not pushed back.
    mutating func begin(now: TimeInterval) {
        if startedAt == nil { startedAt = now }
    }

    /// Stops holding. What was held goes out, first, with the next `route`.
    mutating func end() {
        startedAt = nil
    }

    func hasExpired(now: TimeInterval) -> Bool {
        guard let startedAt else { return false }
        return now - startedAt >= Self.hardCap
    }

    /// The events of one drain, in the order to deliver them now: urgent ones while holding, otherwise everything
    /// held so far followed by the batch. Order among held events, and among delivered ones, is arrival order.
    mutating func route(_ batch: [Event], now: TimeInterval, isUrgent: (Event) -> Bool) -> [Event] {
        if hasExpired(now: now) { end() }
        guard isActive else {
            guard !held.isEmpty else { return batch }
            var delivered = held
            held.removeAll(keepingCapacity: true)
            delivered.append(contentsOf: batch)
            return delivered
        }
        var delivered: [Event] = []
        for event in batch {
            if isUrgent(event) {
                delivered.append(event)
            } else {
                held.append(event)
                heldTotal += 1
            }
        }
        return delivered
    }

    /// Everything held, for an intake that is closing.
    mutating func takeAll() -> [Event] {
        startedAt = nil
        let all = held
        held.removeAll()
        return all
    }
}

/// Which intake events go through during an Overview transition.
enum IntakeQuietPolicy {
    static func isUrgent(_ event: IntakeEvent) -> Bool {
        switch event {
        case .display,
             .systemSleep,
             .systemWake,
             .secureInputStateMayHaveChanged,
             .hotkeyInvocation,
             .ipcCommand,
             .leftMouseDown,
             .leftMouseUp,
             .mouseDragged,
             .mouseMoved,
             .mouseScroll:
            return true
        case let .application(application):
            if case .terminated = application { return true }
            return false
        case .axWindow,
             .activationFactsResolved,
             .focusedAdmissionRetryFactRequestSuperseded,
             .activeSpaceChanged,
             .cgs,
             .intentExpired,
             .nativeFullscreenTransitionExpired,
             .windowConstraintsResolved:
            return false
        }
    }
}
