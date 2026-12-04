// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// When Overview takes keyboard input and what it hands back at close. Pure, so the table is testable.
///
/// Overview never activates the app and, normally, never makes its panel key: keys come from its keyboard event tap
/// (`OverviewKeyTap`, `OverviewKeyboardInputPolicy`), so the app the user was in stays active and key throughout and
/// nothing is activated again at close. Keyboard input starts at a keyboard open, a swipe released towards open, or a
/// close reversed back into an open, and stops when the close begins. Mid-swipe there is no keyboard input to take.
enum OverviewKeyboardFocusPolicy {
    enum Moment: Equatable {
        case beginOpening
        case trackedFrame
        case keyboardOpen
        case swipeCommittedOpen
        case closeReversed
        case closing
    }

    /// Whether Overview starts taking keyboard input at `moment`.
    static func takesKeyboardInput(at moment: Moment) -> Bool {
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
