// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension SkyLight {
    /// The window server property that lets a connection set the cursor while its app is not the active app.
    static let setsCursorInBackgroundKey = "SetsCursorInBackground" as CFString

    /// Lets this app's cursor changes stick while another app is active: without it the window server ignores
    /// `NSCursor.set()` from a background app, so the desktop tile frame's resize cursor never showed. A cursor set
    /// this way lasts until the active app next sets its own. Called once at start-up; fails soft (logged once, the
    /// frame's edge highlight still shows).
    @discardableResult
    func allowCursorChangesInBackground() -> Bool {
        let cid = getMainConnectionID()
        guard cid != 0, let setConnectionProperty = connections.setConnectionProperty else {
            Log.diagnostics.notice("SetsCursorInBackground unavailable: no connection-property symbol")
            FallbackFiringRecorder.shared.note(.skylight, "setsCursorInBackgroundUnavailable")
            return false
        }
        let error = setConnectionProperty(cid, cid, Self.setsCursorInBackgroundKey, kCFBooleanTrue)
        guard error == .success else {
            Log.diagnostics.notice("SetsCursorInBackground refused: CGError \(error.rawValue)")
            FallbackFiringRecorder.shared.note(.skylight, "setsCursorInBackgroundFailed")
            return false
        }
        return true
    }
}
