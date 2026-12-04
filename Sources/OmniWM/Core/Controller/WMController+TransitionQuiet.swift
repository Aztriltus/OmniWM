// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// While an Overview open or close transition runs, the event intake delivers only urgent events and the window-server
/// subscription is not re-sent; both catch up, in order, when it ends, or after `IntakeQuietPeriod.hardCap` at most.
@MainActor
extension WMController {
    func beginTransitionQuietPeriod() {
        guard !isTransitionQuiet else { return }
        isTransitionQuiet = true
        transitionQuietGeneration &+= 1
        let generation = transitionQuietGeneration
        eventIntake.beginQuietPeriod()
        axEventHandler.beginWindowSubscriptionQuiet()
        DispatchQueue.main.asyncAfter(deadline: .now() + IntakeQuietPeriod<Never>.hardCap) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.transitionQuietGeneration == generation else { return }
                self.endTransitionQuietPeriod()
            }
        }
    }

    func endTransitionQuietPeriod() {
        guard isTransitionQuiet else { return }
        isTransitionQuiet = false
        transitionQuietGeneration &+= 1
        eventIntake.endQuietPeriod()
        axEventHandler.endWindowSubscriptionQuiet()
    }
}
