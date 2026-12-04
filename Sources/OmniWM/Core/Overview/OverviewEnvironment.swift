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
    /// Overview is about to take keyboard input (its panel becomes key on the next turn of the run loop). The app is
    /// never activated for it: the panel is non-activating.
    var willTakeKeyboardFocus: () -> Void = {}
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
