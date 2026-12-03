// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import OmniWMIPC
import XCTest

@MainActor
final class ConfigScriptTargetTests: XCTestCase {

    func testLayoutMutationRejectsAWindowSelectedBeforeNativeFocusConfirmation() throws {
        let controller = InputControllerTestSupport.controller(for: self)
        let manager = controller.workspaceManager
        let workspace = try XCTUnwrap(controller.activeWorkspace())
        controller.settings.workspaces.configurations = [WorkspaceConfiguration(
            name: workspace.name,
            layoutType: .niri
        )]
        controller.niriLayoutHandler.enableNiriLayout()
        let engine = try XCTUnwrap(controller.niriEngine)
        let first = WindowToken(pid: 71_305, windowId: 305)
        let second = WindowToken(pid: first.pid, windowId: first.windowId + 1)
        _ = WindowAdmissionTestSupport.track(first, in: workspace.id, controller: controller)
        _ = WindowAdmissionTestSupport.track(second, in: workspace.id, controller: controller)
        let firstNode = engine.addWindow(token: first, to: workspace.id, afterSelection: nil)
        let secondNode = engine.addWindow(token: second, to: workspace.id, afterSelection: firstNode.id)
        _ = manager.setManagedFocus(first, in: workspace.id)
        let target = controller.configScriptTarget()
        manager.withNiriViewportState(for: workspace.id) { $0.selectedNodeId = secondNode.id }
        let column = try XCTUnwrap(engine.findColumn(containing: secondNode, in: workspace.id))
        let before = column.width
        let resize = HotkeyCommand.sizing(.setContainerPrimarySpan(.adjustProportion(12)))
        XCTAssertEqual(manager.nativeManagedFocusToken, first)
        XCTAssertEqual(controller.performConfigScriptCommand(resize, target: target), .staleWindowId)
        XCTAssertEqual(column.width, before)
        _ = manager.beginManagedFocusRequest(second, in: workspace.id, requestId: manager.worldSeq + 1)
        XCTAssertEqual(manager.pendingFocusedToken, second)
        XCTAssertEqual(controller.performConfigScriptCommand(.windowState(.close), target: target), .staleWindowId)
    }

}
