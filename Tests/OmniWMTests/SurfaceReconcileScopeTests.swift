// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class SurfaceReconcileScopeTests: XCTestCase {
    private enum AuxiliaryApply: Equatable {
        case tabRails(count: Int, forceOrdering: Bool)
        case nativeFullscreenPlaceholders(count: Int, forceOrdering: Bool)
    }

    func testCoalescedFullSceneRestackPreservesAuxiliaryForceOrdering() {
        let controller = WindowAdmissionTestSupport.controller(prefix: "SurfaceReconcileScopeTests")
        var applies: [AuxiliaryApply] = []
        let reconciler = SurfaceReconciler(
            controller: controller,
            applyTabRails: { _, infos, forceOrdering in
                applies.append(.tabRails(count: infos.count, forceOrdering: forceOrdering))
            },
            applyNativeFullscreenPlaceholders: { _, placeholders, forceOrdering in
                applies.append(
                    .nativeFullscreenPlaceholders(
                        count: placeholders.count,
                        forceOrdering: forceOrdering
                    )
                )
            }
        )

        reconciler.noteRestackOccurred()
        reconciler.noteWorldChanged()
        reconciler.reconcileNow()

        XCTAssertEqual(
            applies,
            [
                .tabRails(count: 0, forceOrdering: true),
                .nativeFullscreenPlaceholders(count: 0, forceOrdering: true)
            ]
        )
    }

    private func startedController() -> WMController {
        let controller = WindowAdmissionTestSupport.controller(prefix: "SurfaceReconcileScopeTests")
        controller.workspaceManager.applyMonitorConfigurationChange([
            Monitor(
                id: .init(displayId: 812_301),
                displayId: 812_301,
                frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055),
                hasNotch: false,
                name: "Scope"
            )
        ])
        controller.hasStartedServices = true
        addTeardownBlock { @MainActor in
            controller.hasStartedServices = false
            controller.surfaceReconciler.cleanup()
        }
        return controller
    }

    private func tiledWindows(
        count: Int,
        controller: WMController
    ) throws -> (workspaceId: WorkspaceDescriptor.ID, tokens: [WindowToken]) {
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        controller.niriLayoutHandler.enableNiriLayout()
        let engine = try XCTUnwrap(controller.niriEngine)
        let tokens = (0 ..< count).map { WindowToken(pid: 812_201, windowId: 812_210 + $0) }
        for token in tokens {
            _ = controller.workspaceManager.addWindow(
                WindowAdmissionTestSupport.axRef(for: token),
                pid: token.pid,
                windowId: token.windowId,
                to: workspaceId
            )
            controller.workspaceManager.withEngineMutationScope {
                _ = engine.addWindow(token: token, to: workspaceId, afterSelection: nil)
            }
        }
        return (workspaceId, tokens)
    }

    private func hiddenState(_ reason: HiddenReason) -> HiddenState {
        HiddenState(proportionalPosition: .zero, referenceMonitorId: nil, reason: reason)
    }

}
