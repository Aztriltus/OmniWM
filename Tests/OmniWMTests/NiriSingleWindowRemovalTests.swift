// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriSingleWindowRemovalTests: XCTestCase {

    /// Every strip holds the desktop tile as its first column (every layout sync makes sure of it), so the window
    /// left behind is never alone on the strip: it gets no single-window fit and keeps its column. Removing the
    /// column being viewed then keeps the viewport where it was until the layout animates it to the survivor.
    func testColumnWidthRemovalRestartsPendingViewportAnimation() throws {
        let controller = makeController()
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
        // As a layout sync would: the tile is column 0, the windows columns 1 and 2.
        let tile = controller.workspaceManager.withEngineMutationScope { engine.ensureDesktopTile(in: workspaceId) }
        XCTAssertEqual(engine.columns(in: workspaceId).first.map { $0 === tile }, true)
        XCTAssertEqual(engine.columns(in: workspaceId).count, 3)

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
        state.activeColumnIndex = 2
        state.viewOffset = -halfWidth
        state.activatePrevColumnOnRemoval = 1
        _ = controller.workspaceManager.applySessionPatch(
            .init(
                workspaceId: workspaceId,
                viewportState: state,
                rememberedFocusToken: closingToken,
                plannedSeq: controller.workspaceManager.worldSeq
            )
        )
        _ = controller.workspaceManager.removeWindow(pid: closingToken.pid, windowId: closingToken.windowId)

        // Beside the tile, the survivor gets no single-window fit, so activating it keeps the viewport anchor.
        XCTAssertNil(engine.singleWindowLayoutContext(in: workspaceId))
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
        XCTAssertEqual(preLayoutFocusState.activeColumnIndex, 2)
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
        let settings = SettingsStore(runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ))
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
