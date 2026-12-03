// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@preconcurrency import AppKit
import Carbon
import Foundation
import IOKit.hidsystem

@MainActor
final class HotkeyCenter {
    var onCommand: ((HotkeyInvocation) -> Void)?
    let tapOverride: HotkeyTapOperations?

    init(tapOverride: HotkeyTapOperations? = nil) {
        self.tapOverride = tapOverride
    }

    let carbonRegistrations = CarbonHotkeyRegistration()
    private(set) var isRunning = false
    private(set) var commandHotkeysSuspended = false

    private(set) var configuration = HotkeyRuntimeConfiguration()
    private var registrationPlan = HotkeyRegistrationPlan(registrations: [], failures: [:])
    var commandRegistrationPlan: HotkeyRegistrationPlan {
        _read { yield registrationPlan }
    }

    var sideSpecificDispatch: [CommandHotkeyTapMatcher.Entry] = [] {
        didSet { retireRemovedSidedHolds() }
    }

    var heldTapKeys = HeldTapKeys()
    var mouseButtonDispatch: [MouseButtonBinding: HotkeyCommand] = [:]
    var overviewShortcutChords: [KeyBinding] = []
    var presentationShortcutChords: [KeyBinding] = []
    var ruleShortcutChords: [KeyBinding] = []
    var commandKeyTap: CFMachPort?
    var commandKeyRunLoopSource: CFRunLoopSource?

    var registrationFailures: [HotkeyCommand: HotkeyRegistrationFailureReason] = [:]

    isolated deinit {
        carbonRegistrations.unregister()
        stopCommandKeyTap()
        carbonRegistrations.removeEventHandler()
    }

    func handleCarbonHotkey(id: UInt32, kind: UInt32) {
        if let invocation = carbonRegistrations.invocation(id: id, kind: kind) {
            routeHotkeyInvocation(invocation)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        carbonRegistrations.installEventHandler(center: self)

        refreshCommandHotkeyRegistrations()
        DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.start")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        carbonRegistrations.unregister()
        stopCommandKeyTap()
        carbonRegistrations.removeEventHandler()
        DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.stop")
    }

    func setCommandHotkeysSuspended(_ suspended: Bool) {
        guard commandHotkeysSuspended != suspended else { return }
        commandHotkeysSuspended = suspended
        resetTransientInputState(keepHeldKeySuppression: true)
        if isRunning {
            refreshCommandHotkeyRegistrations()
        }
    }

    func updateBindings(_ newBindings: [HotkeyBinding], force: Bool = false) {
        let nextConfiguration = HotkeyRuntimeConfiguration(bindings: newBindings)
        let bindingsChanged = force || nextConfiguration != configuration
        if bindingsChanged {
            configuration = nextConfiguration
            registrationPlan = Self.registrationPlan(for: newBindings)
        }
        if isRunning, bindingsChanged {
            refreshCommandHotkeyRegistrations()
        }
    }

    private func reconcileEventTap(needsSidedTap: Bool = false) {
        tearDownCommandKeyTap()
        guard needsSidedTap || heldTapKeys.hasSuppressedKeys else { return }

        if setupCommandKeyTap() {
            DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.keyTap.installed")
        } else {
            DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.keyTap.failed")
            FallbackFiringRecorder.shared.note(.input, "keyTapSetupFailed")
            heldTapKeys.clear()
        }
        updateEventTapEnablement()
    }

    func refreshCommandHotkeyRegistrations() {
        carbonRegistrations.unregister()
        let plan = commandRegistrationPlan
        registrationFailures = plan.failures

        guard !commandHotkeysSuspended else {
            sideSpecificDispatch = []
            mouseButtonDispatch = [:]
            reconcileEventTap()
            DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.suspended")
            return
        }

        carbonRegistrations.reserveCapacity(plan.registrations.count)
        for registration in plan.registrations where !yieldsCommandShortcut(registration.binding) {
            carbonRegistrations.register(registration, failures: &registrationFailures)
        }

        sideSpecificDispatch = plan.sideSpecificRegistrations.compactMap { registration in
            yieldsCommandShortcut(registration.binding) ? nil : registration.tapEntry
        }
        mouseButtonDispatch = plan.mouseButtonRegistrations
        reconcileEventTap(needsSidedTap: !plan.sideSpecificRegistrations.isEmpty)
        if commandKeyTap == nil {
            for registration in plan.sideSpecificRegistrations {
                registrationFailures[registration.command] = .requiresInputMonitoring
            }
            sideSpecificDispatch = []
        } else if !plan.sideSpecificRegistrations.isEmpty {
            sideSpecificDispatch.reserveCapacity(plan.sideSpecificRegistrations.count)
        }
        updateEventTapEnablement()
        DiagnosticsEventRecorder.shared.recordLifecycle(
            name: "hotkeys.registered registered=\(carbonRegistrations.count) "
                + "failures=\(registrationFailures.count) sided=\(sideSpecificDispatch.count) "
                + "mouse=\(mouseButtonDispatch.count)"
        )
    }

    private func setupCommandKeyTap() -> Bool {
        if commandKeyTap != nil { return true }
        let eventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(userInfo).takeUnretainedValue()
            return MainActor.assumeIsolated {
                center.handleCommandKeyEvent(type: type, event: event)
            }
        }
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        commandKeyTap = if let tapOverride {
            tapOverride.create(CGEventMask(eventMask), callback, selfPtr)
        } else {
            CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(eventMask),
                callback: callback,
                userInfo: selfPtr
            )
        }
        guard let tap = commandKeyTap else {
            FallbackFiringRecorder.shared.note(.input, "keyTapCreateFailed")
            return false
        }
        commandKeyRunLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        guard let source = commandKeyRunLoopSource else {
            tearDownCommandKeyTap()
            FallbackFiringRecorder.shared.note(.input, "keyTapRunLoopSourceFailed")
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        setTap(tap, enabled: true)
        return true
    }

    func resetTransientInputState(reconcileTap: Bool = true, keepHeldKeySuppression: Bool = false) {
        if keepHeldKeySuppression {
            retireHeldBindings()
        } else {
            heldTapKeys.clear()
        }
        heldTapKeys.suppressed.removeAll()
        if reconcileTap { updateEventTapEnablement() }
    }

    func stopCommandKeyTap() {
        resetTransientInputState()
        tearDownCommandKeyTap()
    }

    private func tearDownCommandKeyTap() {
        EventTapTeardown.tearDown(
            tap: &commandKeyTap,
            runLoopSource: &commandKeyRunLoopSource,
            operations: tapOverride?.teardown ?? .live
        )
    }

    func routeHotkeyInvocation(_ invocation: HotkeyInvocation) {
        onCommand?(invocation)
    }

    func updateEventTapEnablement() {
        guard let tap = commandKeyTap else { return }
        let enabled = !sideSpecificDispatch.isEmpty || heldTapKeys.hasSuppressedKeys
        if isTapEnabled(tap) != enabled {
            setTap(tap, enabled: enabled)
        }
    }

    func releaseSuppressedKey(_ keyCode: UInt32) -> Bool {
        let outcome = heldTapKeys.keyUp(keyCode)
        if case .pass = outcome { return false }
        if case let .releaseInvocation(invocation, _) = outcome {
            routeHotkeyInvocation(invocation)
        }
        if !heldTapKeys.hasSuppressedKeys { updateEventTapEnablement() }
        return true
    }
}

extension HotkeyCenter {
    func handleCommandKeyEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout:
            InputTapHealth.recordTapDisabled(mouse: false, byTimeout: true)
            if let tap = commandKeyTap {
                setTap(tap, enabled: true)
            }
            resetTransientInputState()
            return Unmanaged.passUnretained(event)
        case .tapDisabledByUserInput:
            InputTapHealth.recordTapDisabled(mouse: false, byTimeout: false)
            resetTransientInputState(reconcileTap: commandKeyTap.map { isTapEnabled($0) } == true)
            return Unmanaged.passUnretained(event)
        case _ where !isRunning:
            return Unmanaged.passUnretained(event)
        case .keyDown:
            let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
            if dispatchCommandKeyDown(
                keyCode: keyCode, rawFlags: event.flags.rawValue,
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            ) {
                return nil
            }
            return Unmanaged.passUnretained(event)
        case .keyUp:
            let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
            if releaseSuppressedKey(keyCode) {
                return nil
            }
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    func dispatchMouseButton(_ button: Int64, flags: CGEventFlags) -> Bool {
        guard isRunning, !mouseButtonDispatch.isEmpty else { return false }
        let modifiers = ModifierFlagMask.carbonModifiers(independent: flags.rawValue)
        guard let binding = MouseButtonBinding(button: button, modifiers: modifiers),
              let command = mouseButtonDispatch[binding]
        else { return false }
        InputTrace.record("hotkey.mouse cmd=\(command.displayName)")
        routeHotkeyInvocation(HotkeyInvocation(command: command))
        return true
    }
}
