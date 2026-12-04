// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    func supportsColumnScroll(in controller: WMController) -> Bool {
        controller.niriEngine != nil
    }

    func gestureColumnScrollAxis(
        workspaceId: WorkspaceDescriptor.ID,
        monitor: Monitor,
        supportsColumnScroll: Bool
    ) -> GestureAxis {
        guard let engine = controller?.niriEngine, supportsColumnScroll else { return .horizontal }
        return resolvedNiriOrientation(engine: engine, workspaceId: workspaceId, monitor: monitor) == .horizontal
            ? .horizontal
            : .vertical
    }
}
