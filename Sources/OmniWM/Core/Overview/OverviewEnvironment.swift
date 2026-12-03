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

enum OverviewPhysicalHotkeyAction: Equatable {
    case dismissSelection
    case activateSelection
}

@MainActor
struct OverviewEnvironment {
    var frontmostApplicationPID: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var currentProcessID: () -> pid_t = { getpid() }
    var activateOmniWM: () -> Void = { NSApp.activate(ignoringOtherApps: true) }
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
        entry.target.hostedMetadata?.title
            ?? AXWindowService.titlePreferFast(windowId: UInt32(entry.windowId))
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
