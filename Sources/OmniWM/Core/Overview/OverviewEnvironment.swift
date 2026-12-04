// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

enum OverviewHotkeyDisposition: Equatable {
    case inactive
    case handled
    case blocked
}


@MainActor
struct OverviewEnvironment {
    var frontmostApplicationPID: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var currentProcessID: () -> pid_t = { getpid() }
    /// Overview is about to take keyboard input (from the keyboard event tap, or in the fallback by its panel becoming
    /// key once the zoom has settled). The app is never activated for it.
    var willTakeKeyboardFocus: () -> Void = {}
    /// Starts the keyboard event tap with a routing; false when there is no tap to take keys (not installed, or no
    /// permission), and Overview falls back to a key panel.
    var startKeyRouting: (
        OverviewKeyRouting,
        @escaping OverviewKeyTap.Deliver,
        @escaping @Sendable () -> Void
    ) -> Bool = { routing, deliver, onLost in
        OverviewKeyTap.shared.start(routing, deliver: deliver, onLost: onLost)
    }

    var stopKeyRouting: () -> Void = { OverviewKeyTap.shared.stop() }
    /// Whether this app is the active one; only then does a cancelled Overview hand activation back.
    var omniWMIsActive: () -> Bool = { NSRunningApplication.current.isActive }
    var activateApplication: (pid_t) -> Void = { pid in
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    }

    var addLocalEventMonitor: (
        NSEvent.EventTypeMask,
        @escaping (NSEvent) -> NSEvent?
    ) -> Any? = { mask, handler in
        NSEvent.addLocalMonitorForEvents(matching: mask, handler: handler)
    }

    var removeEventMonitor: (Any) -> Void = { monitor in
        NSEvent.removeMonitor(monitor)
    }

    var notificationCenter: NotificationCenter = .default
    var workspaceNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    var schedulePostCloseHandoff: (@escaping @MainActor () -> Void) -> Void = { handoff in
        Task { @MainActor in
            await Task.yield()
            handoff()
        }
    }

    var windowTitle: (WindowState) -> String? = { entry in
        AXWindowService.titlePreferFast(windowId: UInt32(entry.windowId))
    }

    var windowFrame: (WindowState) -> CGRect? = { entry in
        guard let axRef = entry.axRef else { return nil }
        return AXWindowService.framePreferFast(axRef)
    }

    var onThumbnailCaptureStarted: () -> Void = {}
    var onCachedProjectionRefreshed: (Set<WorkspaceDescriptor.ID>) -> Void = { _ in }
}

extension OverviewController {
    enum OverviewDismissReason {
        case cancel
        case selection
        case workspaceActivation
        case externalDeactivation

        var shouldRestorePreviousApplication: Bool {
            switch self {
            case .cancel:
                true
            case .selection,
                 .workspaceActivation,
                 .externalDeactivation:
                false
            }
        }
    }
}
