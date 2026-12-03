// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import OmniWMIPC

@MainActor
struct IPCWindowMarkRequestExecutor {
    private let controller: WMController

    init(controller: WMController) {
        self.controller = controller
    }

    func response(for request: IPCWindowMarkRequest, id: String) -> IPCResponse {
        let action: WindowMarkAction
        switch request {
        case .list: return .success(id: id, kind: .windowMark, status: .executed)
        case let .set(name): action = .init(kind: .set, name: name)
        case let .focus(name): action = .init(kind: .focus, name: name)
        case let .summon(name): action = .init(kind: .summon, name: name)
        case let .remove(name): action = .init(kind: .remove, name: name)
        }
        controller.noteUserAction()
        do {
            _ = try controller.performWindowMark(action, focus: .actionTime)
            return .success(id: id, kind: .windowMark, status: .executed)
        } catch {
            return .failure(id: id, kind: .windowMark, code: .windowActionFailed)
        }
    }
}

extension IPCWindowOpaqueID {
    static func encode(token: WindowToken, sessionToken: String) -> String {
        encode(pid: token.pid, windowId: token.windowId, sessionToken: sessionToken)
    }
}
