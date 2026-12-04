// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// Where a layout refresh takes a window's current frame from when it parks a window off the edge or brings one back.
/// Pure, so the choice is testable.
///
/// Outside an Overview transition the window server is asked, as before: one batched `SLSWindowQueryWindows` for the
/// windows being parked, or one query per window. That is a synchronous round trip on the main thread. While an
/// Overview open or close runs (the transition quiet period), the app's own record comes first: the frame ledger's
/// last-applied frame, or the frame a park was asked for (`AXManager.knownFrame`). Overview does not move windows,
/// and the strip's frames are written by the app, so the ledger matches the window. Only a window the ledger has no
/// frame for is still asked about. Readings of 2026-12-04: the immediate relayout a selection close requests stalled
/// the close 50 to 80 ms in, in `WindowBoundsQuery.read` under `layout_refresh`.
struct LayoutFrameReadPolicy: Equatable {
    /// An Overview open or close transition is running.
    let duringTransition: Bool

    /// Whether frames the app already knows are used before the window server is asked. A caller may ask for this
    /// itself (a slide in flight); a transition always does.
    func trustsKnownFrames(requested: Bool) -> Bool {
        requested || duringTransition
    }

    /// A window's frame: during a transition the known frame when there is one, otherwise `read()` (the window
    /// server). `read` is not called when the known frame is used.
    func frame(known: CGRect?, read: () -> CGRect?) -> CGRect? {
        if duringTransition, let known { return known }
        return read()
    }
}
