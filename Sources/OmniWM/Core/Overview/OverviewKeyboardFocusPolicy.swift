// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// When Overview takes keyboard input and what it hands back at close. Pure, so the table is testable.
///
/// Overview never activates the app: its panel is non-activating and becomes key on its own, so the app the user was
/// in stays active throughout and nothing is activated again at close. The panel becomes key only at moments that are
/// not the first frames of a transition: a keyboard open (while it waits for its pictures, before the zoom starts), a
/// swipe released towards open (the spring then runs on the render server), or a close reversed back into an open.
/// Mid-swipe there is no keyboard input to take.
enum OverviewKeyboardFocusPolicy {
    enum Moment: Equatable {
        case beginOpening
        case trackedFrame
        case keyboardOpen
        case swipeCommittedOpen
        case closeReversed
        case closing
    }

    /// Whether the panel becomes key (on the next turn of the run loop) at `moment`.
    static func makesPanelKey(at moment: Moment) -> Bool {
        switch moment {
        case .keyboardOpen,
             .swipeCommittedOpen,
             .closeReversed:
            true
        case .beginOpening,
             .trackedFrame,
             .closing:
            false
        }
    }

    /// Overview activates the app at none of them.
    static func activatesApplication(at _: Moment) -> Bool {
        false
    }

    /// Whether closing hands activation back to the app that was frontmost when Overview opened. Only a cancel (or a
    /// selection that found no window) wants it, and only if this app is active now, which Overview itself never
    /// causes: otherwise that app is still active and takes its key window back when the panel orders out.
    static func restoresPreviousApplication(
        wantsRestore: Bool,
        previousApplicationKnown: Bool,
        thisAppIsActive: Bool
    ) -> Bool {
        wantsRestore && previousApplicationKnown && thisAppIsActive
    }
}
