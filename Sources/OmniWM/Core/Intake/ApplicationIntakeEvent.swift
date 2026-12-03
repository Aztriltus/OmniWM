// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import Synchronization

enum ApplicationIntakeEvent: Sendable {
    case activated(pid: pid_t)
    case deactivated(pid: pid_t)
    case hidden(pid: pid_t)
    case launched(pid: pid_t)
    case terminated(pid: pid_t, frontmostPID: pid_t?)
    case unhidden(pid: pid_t)
}

extension EventIntake {
    @discardableResult
    nonisolated static func postApplication(_ event: ApplicationIntakeEvent) -> Bool {
        guard let intake = active else { return false }
        return intake.enqueue(.application(event))
    }

    nonisolated static func observeApplication(_ event: ApplicationIntakeEvent) -> IntakeEvent {
        .application(event)
    }
}
