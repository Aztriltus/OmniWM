// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@preconcurrency import AppKit
import Carbon
import IOKit.hidsystem

struct HotkeyInvocation: Equatable, Sendable {
    let action: ShortcutAction
    /// The key is being held and macOS repeated it.
    let isRepeat: Bool

    init(action: ShortcutAction, isRepeat: Bool = false) {
        self.action = action
        self.isRepeat = isRepeat
    }
}

/// Registers the shortcut table with Carbon for the current modifier. A combination the system
/// already owns is skipped; the rest still work.
@MainActor
final class HotkeyCenter {
    var onInvocation: ((HotkeyInvocation) -> Void)?

    private(set) var isRunning = false
    private(set) var modifier = ShortcutModifier.default
    private var handler: EventHandlerRef?
    private var references: [EventHotKeyRef] = []
    private var actionsById: [UInt32: ShortcutAction] = [:]
    private var pressed: Set<UInt32> = []
    /// Shortcuts that could not be registered for the current modifier.
    private(set) var unavailable: Set<ShortcutAction> = []

    private static let signature = OSType(0x5A4D_4E49) // "ZMNI"

    isolated deinit {
        unregisterAll()
        removeEventHandler()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        installEventHandler()
        registerAll()
        DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.start")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        unregisterAll()
        removeEventHandler()
        DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.stop")
    }

    func setModifier(_ modifier: ShortcutModifier) {
        guard modifier != self.modifier else { return }
        self.modifier = modifier
        guard isRunning else { return }
        unregisterAll()
        registerAll()
    }

    private func registerAll() {
        unavailable = []
        for (index, shortcut) in ShortcutTable.all.enumerated() {
            let id = UInt32(index + 1)
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                shortcut.keyCode,
                shortcut.carbonModifiers(with: modifier),
                EventHotKeyID(signature: Self.signature, id: id),
                GetApplicationEventTarget(),
                0,
                &reference
            )
            guard status == noErr, let reference else {
                unavailable.insert(shortcut.action)
                continue
            }
            references.append(reference)
            actionsById[id] = shortcut.action
        }
        DiagnosticsEventRecorder.shared.recordLifecycle(
            name: "hotkeys.registered registered=\(references.count) failures=\(unavailable.count)"
        )
    }

    private func unregisterAll() {
        for reference in references {
            UnregisterEventHotKey(reference)
        }
        references.removeAll()
        actionsById.removeAll()
        pressed.removeAll()
    }

    private func installEventHandler() {
        guard handler == nil else { return }
        var eventSpecs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let callback: EventHandlerUPP = { _, event, userData in
            guard let userData, let event else { return noErr }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            let kind = GetEventKind(event)
            MainActor.assumeIsolated {
                center.handleHotkey(id: hotKeyID.id, released: kind == UInt32(kEventHotKeyReleased))
            }
            return noErr
        }
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), callback, 2, &eventSpecs, selfPointer, &handler)
    }

    private func removeEventHandler() {
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    private func handleHotkey(id: UInt32, released: Bool) {
        if released {
            pressed.remove(id)
            return
        }
        guard let action = actionsById[id] else { return }
        let isRepeat = !pressed.insert(id).inserted
        InputTrace.record("hotkey.carbon action=\(action.rawValue)")
        onInvocation?(HotkeyInvocation(action: action, isRepeat: isRepeat))
    }

    /// Forgets keys held across a pause or a lost key-up.
    func resetTransientInputState() {
        pressed.removeAll()
    }
}

extension HotkeyCenter {
    nonisolated static func inputMonitoringAccessGranted() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    nonisolated static func requestInputMonitoringAccess() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }
}
