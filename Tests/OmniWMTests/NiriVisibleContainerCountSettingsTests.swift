// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriVisibleContainerCountSettingsTests: XCTestCase {
    private struct Fixture {
        let controller: WMController
        let engine: NiriLayoutEngine
        let leftMonitor: Monitor
        let rightMonitor: Monitor
        let leftWorkspaceId: WorkspaceDescriptor.ID
        let rightWorkspaceId: WorkspaceDescriptor.ID
    }

    private func drawnWidths(_ fixture: Fixture) -> [CGFloat] {
        let gap = fixture.controller.innerGap(for: fixture.leftMonitor)
        fixture.controller.workspaceManager.withEngineMutationScope(in: fixture.leftWorkspaceId) {
            _ = fixture.engine.calculateLayoutWithVisibility(
                state: fixture.controller.workspaceManager.niriViewportState(for: fixture.leftWorkspaceId),
                workspaceId: fixture.leftWorkspaceId,
                monitorFrame: fixture.controller.insetWorkingFrame(for: fixture.leftMonitor),
                gaps: (horizontal: gap, vertical: gap),
                orientation: .horizontal
            )
        }
        return fixture.engine.columns(in: fixture.leftWorkspaceId).map(\.cachedWidth)
    }

    private func overrideSpan(
        _ span: NiriContainerPrimarySpanOverride?,
        on monitor: Monitor,
        fixture: Fixture
    ) {
        var monitorSettings = fixture.controller.settings.niri.settings(for: monitor)
            ?? MonitorNiriSettings(monitorName: monitor.name)
        monitorSettings.defaultContainerPrimarySpan = span
        fixture.controller.settings.niri.update(monitorSettings, for: monitor)
        fixture.controller.updateMonitorNiriSettings()
    }

    private func overrideVisibleContainerCount(_ count: Int, on monitor: Monitor, fixture: Fixture) {
        var monitorSettings = fixture.controller.settings.niri.settings(for: monitor)
            ?? MonitorNiriSettings(monitorName: monitor.name)
        monitorSettings.visibleContainerCount = count
        fixture.controller.settings.niri.update(monitorSettings, for: monitor)
        fixture.controller.updateMonitorNiriSettings()
    }

    private func widths(_ fixture: Fixture) -> (left: [CGFloat], right: [CGFloat]) {
        func proportions(_ workspaceId: WorkspaceDescriptor.ID) -> [CGFloat] {
            fixture.engine.columns(in: workspaceId).map { column in
                if case let .proportion(value) = column.width { return value }
                return -1
            }
        }
        return (proportions(fixture.leftWorkspaceId), proportions(fixture.rightWorkspaceId))
    }

    private func makeMonitor(displayId: CGDirectDisplayID, x: CGFloat) -> Monitor {
        let frame = CGRect(x: x, y: 0, width: 1600, height: 900)
        return Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Visible Containers \(displayId)"
        )
    }
}
