// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension AppDelegate {
    func prepareShellForQuit(controller: WMController) async -> Bool {
        controller.shellAppWindowManager.shutdown()
        await controller.workspaceBarManager.flushShellForQuit()
        return true
    }
}
