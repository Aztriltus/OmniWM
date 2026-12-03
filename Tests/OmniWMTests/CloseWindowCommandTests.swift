// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import CoreGraphics
import Foundation
@testable import OmniWM
import OmniWMIPC
import XCTest

final class CloseWindowCommandTests: XCTestCase {
    func testCloseFocusedWindowSpecRegistered() throws {
        let spec = try XCTUnwrap(ActionCatalog.spec(for: .windowState(.close)))

        XCTAssertEqual(spec.id, "closeFocusedWindow")
        XCTAssertEqual(spec.title, "Close Focused Window")
        XCTAssertEqual(spec.layoutCompatibility, .shared)
        XCTAssertEqual(spec.defaultBinding, .unassigned)
        XCTAssertEqual(spec.ipcCommandName, .windowState(.close))
        XCTAssertNotNil(spec.ipcDescriptor)
        XCTAssertEqual(HotkeyBindingRegistry.command(for: "closeFocusedWindow"), .windowState(.close))
    }

    func testCloseFocusedWindowJSONRoundTripAndManifestResolves() throws {
        XCTAssertEqual(IPCCommandRequest(.windowState(.close)).name, .windowState(.close))
        let data = try JSONEncoder().encode(IPCCommandRequest(.windowState(.close)))
        XCTAssertEqual(try JSONDecoder().decode(IPCCommandRequest.self, from: data), .init(.windowState(.close)))

        let descriptors = IPCAutomationManifest.commandDescriptors(matching: ["close-focused-window"])
        let descriptor = try XCTUnwrap(descriptors.first { $0.name == .windowState(.close) })
        XCTAssertEqual(descriptor.commandWords, ["close-focused-window"])
        XCTAssertEqual(try IPCCommandRequest(name: descriptor.name, argumentValues: []), .init(.windowState(.close)))
    }

    @MainActor
    func testRouterRejectsMalformedStaleAndUnknownWindowIds() {
        let controller = WindowAdmissionTestSupport.controller(prefix: "CloseWindowCommandTests")
        let router = IPCCommandRouter(controller: controller, sessionToken: "test")

        XCTAssertEqual(router.handle(IPCWindowRequest(name: .close, windowId: "nope")), .invalidArguments)
        XCTAssertEqual(
            router.handle(IPCWindowRequest(
                name: .close,
                windowId: IPCWindowOpaqueID.encode(pid: 492_001, windowId: 1, sessionToken: "other")
            )),
            .staleWindowId
        )
        XCTAssertEqual(
            router.handle(IPCWindowRequest(
                name: .close,
                windowId: IPCWindowOpaqueID.encode(pid: 492_001, windowId: 1, sessionToken: "test")
            )),
            .notFound
        )
        XCTAssertEqual(controller.closeFocusedWindow(), .notFound)
    }

    @MainActor
    func testWindowCloseReportsWindowActionFailedAndRetainsEntry() throws {
        let controller = WindowAdmissionTestSupport.controller(prefix: "CloseWindowCommandTests")
        let frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 1),
            displayId: 1,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Close"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspaceId = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "1", createIfMissing: true))
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        let token = WindowToken(pid: 492_002, windowId: 492_102)
        _ = controller.workspaceManager.addWindow(
            WindowAdmissionTestSupport.axRef(for: token),
            pid: token.pid,
            windowId: token.windowId,
            to: workspaceId
        )
        let router = IPCCommandRouter(controller: controller, sessionToken: "test")

        let result = router.handle(IPCWindowRequest(
            name: .close,
            windowId: IPCWindowOpaqueID.encode(pid: token.pid, windowId: token.windowId, sessionToken: "test")
        ))

        XCTAssertEqual(result, .windowActionFailed)
        XCTAssertNotNil(controller.workspaceManager.entry(for: token))
    }
}
