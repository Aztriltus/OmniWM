// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import Foundation
import os

/// Overview's keyboard input, taken from the event stream instead of by making its panel key.
///
/// A keyboard event tap of its own (key-down and modifier changes), on a thread of its own so it never waits behind
/// the mouse tap's synchronous hops to the main thread. It is made once (`install`, at Overview's prewarm) and left
/// disabled, so outside Overview it is not in the event path at all and adds no latency; it is enabled when Overview
/// takes keyboard input and disabled when the close begins, both on the tap's own thread. The decision per event is a
/// read of one lock-protected value (`OverviewKeyRouting`); consumed key-downs go to the main actor asynchronously, in
/// order, and the tap never waits for them.
final class OverviewKeyTap: @unchecked Sendable {
    static let shared = OverviewKeyTap()

    typealias Deliver = @Sendable (OverviewKeyPress) -> Void

    private struct State {
        var routing = OverviewKeyRouting.closed
        var deliver: Deliver?
        var onLost: (@Sendable () -> Void)?
        var installed = false
        var disabledBySystem = false
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let host = InputTapThread()
    private var runLoop: CFRunLoop?
    /// Written once, on the main thread, before `installed` is set; read only after it.
    private var tap: CFMachPort?

    var isInstalled: Bool {
        state.withLock { $0.installed }
    }

    /// Made and installed, and not disabled by the system since it was last enabled.
    var isLive: Bool {
        state.withLock { $0.installed && !$0.disabledBySystem }
    }

    /// Makes the tap, disabled. Needs Accessibility (an active keyboard tap); returns whether it exists.
    @MainActor
    @discardableResult
    func install() -> Bool {
        if isInstalled { return true }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: nil
        ) else {
            FallbackFiringRecorder.shared.note(.input, "overviewKeyTapCreateFailed")
            return false
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            FallbackFiringRecorder.shared.note(.input, "overviewKeyTapRunLoopSourceFailed")
            return false
        }
        CGEvent.tapEnable(tap: tap, enable: false)
        let loop = host.startAndGetRunLoop()
        runLoop = loop
        CFRunLoopAddSource(loop, source, .commonModes)
        self.tap = tap
        state.withLock { $0.installed = true }
        DiagnosticsEventRecorder.shared.recordLifecycle(name: "overview.keyTap.installed")
        return true
    }

    /// Starts taking keys with `routing`; returns whether the tap is there to take them.
    func start(_ routing: OverviewKeyRouting, deliver: @escaping Deliver, onLost: @escaping @Sendable () -> Void) -> Bool {
        let installed = state.withLock { state -> Bool in
            state.routing = routing
            state.deliver = deliver
            state.onLost = onLost
            state.disabledBySystem = false
            return state.installed
        }
        guard installed, let tap else { return false }
        setEnabled(tap, true)
        return true
    }

    /// Stops taking keys at once; the tap leaves the event path on its own thread a moment later.
    func stop() {
        let installed = state.withLock { state -> Bool in
            state.routing = .closed
            state.deliver = nil
            state.onLost = nil
            return state.installed
        }
        if installed, let tap { setEnabled(tap, false) }
    }

    private func setEnabled(_ tap: CFMachPort, _ enabled: Bool) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
            CGEvent.tapEnable(tap: tap, enable: enabled)
        }
        CFRunLoopWakeUp(runLoop)
    }

    private static let callback: CGEventTapCallBack = { _, type, event, _ in
        OverviewKeyTap.shared.handle(type: type, event: event)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let (onLost, open) = state.withLock { state in
                (state.onLost, state.routing.isOpen && state.installed)
            }
            InputTapHealth.recordTapDisabled(mouse: false, byTimeout: type == .tapDisabledByTimeout)
            if open, let tap {
                // A timeout is re-enabled straight away; disabled by user input (Secure Event Input) it stays
                // disabled until the next open, and Overview falls back to a key panel.
                if type == .tapDisabledByTimeout {
                    CGEvent.tapEnable(tap: tap, enable: true)
                } else {
                    state.withLock { $0.disabledBySystem = true }
                    onLost?()
                }
            }
            return Unmanaged.passUnretained(event)
        }
        let (routing, deliver) = state.withLock { ($0.routing, $0.deliver) }
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        switch routing.route(type, keyCode: keyCode, flags: flags) {
        case .pass:
            return Unmanaged.passUnretained(event)
        case let .consume(shouldDeliver):
            if shouldDeliver, let deliver {
                deliver(OverviewKeyPress(
                    keyCode: keyCode,
                    modifierFlags: flags,
                    characters: Self.characters(of: event),
                    isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                ))
            }
            return nil
        }
    }

    private static func characters(of event: CGEvent) -> String? {
        var length = 0
        var units = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        return OverviewKeyText.characters(from: Array(units.prefix(max(0, min(length, units.count)))))
    }
}
