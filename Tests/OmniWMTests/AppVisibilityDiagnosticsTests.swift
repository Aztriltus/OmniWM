// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class AppVisibilityDiagnosticsTests: XCTestCase {

    func testParkAuditReadsAllItsWindowsInOneQuery() throws {
        let controller = makeController()
        let workspaceId = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "1", createIfMissing: true))
        let shown = addWindow(pid: 881_005, windowId: 881_105, workspaceId: workspaceId, controller: controller)
        let parked = addWindow(pid: 881_006, windowId: 881_106, workspaceId: workspaceId, controller: controller)
        controller.workspaceManager.setHiddenState(
            HiddenState(proportionalPosition: .zero, referenceMonitorId: nil, reason: .layoutTransient(.right)),
            for: parked
        )
        var queries: [[UInt32]] = []
        controller.layoutRefreshController.windowBoundsProvider = { ids in
            queries.append(ids)
            return [
                UInt32(shown.windowId): CGRect(x: 0, y: 0, width: 400, height: 300),
                UInt32(parked.windowId): CGRect(x: -100_000, y: -100_000, width: 400, height: 300)
            ]
        }
        ParkVisibilityAudit.shared.beginCapture()
        defer { ParkVisibilityAudit.shared.endCapture() }

        controller.layoutRefreshController.auditParkVisibility(displayId: 1)

        XCTAssertEqual(queries.count, 1)
        XCTAssertEqual(Set(queries.first ?? []), [UInt32(shown.windowId), UInt32(parked.windowId)])
        let dump = ParkVisibilityAudit.shared.dump()
        XCTAssertTrue(dump.contains("visible=[\(shown.windowId)]"), dump)
        XCTAssertTrue(dump.contains("parked=1"), dump)
    }

    private func makeController() -> WMController {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMAppVisibilityDiagnosticsTests-\(UUID().uuidString)", isDirectory: true)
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
        return WMController(settings: settings)
    }

    private func addWindow(
        pid: pid_t,
        windowId: Int,
        workspaceId: WorkspaceDescriptor.ID,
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
