// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriSingleWindowRemovalTests: XCTestCase {

    func testColumnWidthRemovalRestartsPendingViewportAnimation() throws {
        let controller = makeController()
        controller.settings.niri.singleWindowFit = SingleWindowFit(mode: .containerPrimarySpan)
        let workspaceId = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "1", createIfMissing: true))
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        controller.niriLayoutHandler.enableNiriLayout()

        let firstToken = addWindow(pid: 891_011, windowId: 891_111, to: workspaceId, controller: controller)
        let closingToken = addWindow(pid: 891_012, windowId: 891_112, to: workspaceId, controller: controller)
        let engine = try XCTUnwrap(controller.niriEngine)
        let firstNode = engine.addWindow(token: firstToken, to: workspaceId, afterSelection: nil)
        let closingNode = engine.addWindow(
            token: closingToken,
            to: workspaceId,
            afterSelection: firstNode.id,
            focusedToken: firstToken
        )

        let monitor = try XCTUnwrap(controller.workspaceManager.monitor(for: workspaceId))
        let workingFrame = controller.insetWorkingFrame(for: monitor)
        let halfWidth = workingFrame.width / 2
        let oldFirstFrame = workingFrame.offsetBy(dx: -halfWidth, dy: 0)
        let oldClosingFrame = CGRect(
            x: workingFrame.midX,
            y: workingFrame.minY,
            width: halfWidth,
            height: workingFrame.height
        )
        firstNode.frame = oldFirstFrame
        firstNode.renderedFrame = oldFirstFrame
        closingNode.frame = oldClosingFrame
        closingNode.renderedFrame = oldClosingFrame
        if let column = engine.column(of: firstNode) {
            column.width = .proportion(1)
            column.cachedWidth = workingFrame.width
            column.hasManualSingleWindowWidthOverride = true
        }

        var state = controller.workspaceManager.niriViewportState(for: workspaceId)
        state.selectedNodeId = closingNode.id
        state.activeColumnIndex = 1
        state.viewOffset = -halfWidth
        state.activatePrevColumnOnRemoval = 0
        _ = controller.workspaceManager.applySessionPatch(
            .init(
                workspaceId: workspaceId,
                viewportState: state,
                rememberedFocusToken: closingToken,
                plannedSeq: controller.workspaceManager.worldSeq
            )
        )
        _ = controller.workspaceManager.removeWindow(pid: closingToken.pid, windowId: closingToken.windowId)

        var preLayoutFocusState = state
        controller.niriLayoutHandler.activateNode(
            firstNode,
            in: workspaceId,
            state: &preLayoutFocusState,
            options: .init(
                activateWindow: false,
                ensureVisible: false,
                preserveViewportAnchor: true,
                layoutRefresh: false,
                axFocus: false,
                startAnimation: false
            )
        )
        XCTAssertEqual(preLayoutFocusState.activeColumnIndex, 1)
        XCTAssertEqual(preLayoutFocusState.viewOffset, -halfWidth)

        let plan = try XCTUnwrap(
            controller.workspaceManager.withEngineMutationScope {
                controller.niriLayoutHandler.layoutWithNiriEngine(
                    activeWorkspaces: [workspaceId],
                    useScrollAnimationPath: true,
                    removalSeeds: [
                        workspaceId: NiriWindowRemovalSeed(
                            removedNodeIds: [closingNode.id],
                            oldFrames: [firstToken: oldFirstFrame, closingToken: oldClosingFrame],
                            removedColumn: true
                        )
                    ]
                ).first
            }
        )

        let viewportState = try XCTUnwrap(plan.sessionPatch.viewportState)
        XCTAssertTrue(viewportState.hasPendingOffsetAnimation)
        XCTAssertTrue(plan.animationDirectives.contains { directive in
            if case let .startNiriScroll(directiveWorkspaceId) = directive {
                return directiveWorkspaceId == workspaceId
            }
            return false
        })
    }

    private func makeController() -> WMController {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMNiriSingleWindowRemovalTests-\(UUID().uuidString)", isDirectory: true)
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
        return WMController(
            settings: settings,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
    }

    private func addWindow(
        pid: pid_t,
        windowId: Int,
        to workspaceId: WorkspaceDescriptor.ID,
        controller: WMController
    ) -> WindowToken {
        controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId),
            pid: pid,
            windowId: windowId,
            to: workspaceId
        )
    }
}
